------------------------- MODULE RxDBReplicationCore -------------------------
(***************************************************************************)
(* Shared pure TLA+ protocol operators and safety invariant predicates     *)
(* used by both:                                                           *)
(*   - RxDBReplicationProtocol.tla (exhaustive bounded model checking)     *)
(*   - TraceValidation.tla (TLC trace validation against live .NET runs)   *)
(*                                                                         *)
(* Keeping checkpoint comparison, tie-tolerant pull pagination, push       *)
(* conflict categorization, batch write authorization, and safety          *)
(* invariant predicates in one shared module guarantees zero semantic      *)
(* drift between model checking and runtime trace validation.              *)
(***************************************************************************)

EXTENDS Naturals, Sequences, FiniteSets

-----------------------------------------------------------------------------
(* Constants & sentinel values                                             *)
-----------------------------------------------------------------------------

\* Sub-millisecond tick granularity: 2 ticks per millisecond.
\* Odd timestamps represent sub-millisecond fractional digits (e.g. .0015000Z)
\* that truncate strictly downwards under 3-digit millisecond serialization.
SubTicksPerMs == 2
TruncMs(t) == (t \div SubTicksPerMs) * SubTicksPerMs

\* Sentinel representing absent document (null in C#)
NoDoc == [absent |-> TRUE]

ZeroCp == [updatedAt |-> 0, id |-> 0]

-----------------------------------------------------------------------------
(* Checkpoint order & document projection helpers                          *)
-----------------------------------------------------------------------------

\* Total order on (UpdatedAt, Id) checkpoints matching QueryResolver.PullDocumentsAsync
CpGt(cp1, cp2) ==
    \/ cp1.updatedAt > cp2.updatedAt
    \/ (cp1.updatedAt = cp2.updatedAt /\ cp1.id > cp2.id)

CpLeq(cp1, cp2) ==
    \/ cp1.updatedAt < cp2.updatedAt
    \/ (cp1.updatedAt = cp2.updatedAt /\ cp1.id <= cp2.id)

CurrentVer(doc) ==
    IF doc = NoDoc THEN 0 ELSE doc.ver

ClientDoc(doc) ==
    IF doc = NoDoc
    THEN NoDoc
    ELSE [ver |-> doc.ver, val |-> doc.val, isDeleted |-> doc.isDeleted]

LocalVer(ldoc) ==
    IF ldoc = NoDoc THEN 0 ELSE ldoc.ver

-----------------------------------------------------------------------------
(* Tie-tolerant pull pagination (QueryResolver<TDocument>)                 *)
-----------------------------------------------------------------------------

\* QueryResolver predicate: d.UpdatedAt > cp.UpdatedAt \/ (d.UpdatedAt == cp.UpdatedAt /\ d.Id > cp.Id)
DocAfterCp(st, d, cp) ==
    /\ st[d] # NoDoc
    /\ \/ st[d].updatedAt > cp.updatedAt
       \/ (st[d].updatedAt = cp.updatedAt /\ d > cp.id)

EligibleDocIdsIn(st, docIds, cp) ==
    { d \in docIds : DocAfterCp(st, d, cp) }

DocLt(st, d1, d2) ==
    \/ st[d1].updatedAt < st[d2].updatedAt
    \/ (st[d1].updatedAt = st[d2].updatedAt /\ d1 < d2)

MinDocId(st, S) ==
    CHOOSE d \in S : \A other \in S \ {d} : DocLt(st, d, other)

RECURSIVE TakeOrdered(_, _, _)
TakeOrdered(st, S, k) ==
    IF k = 0 \/ S = {}
    THEN <<>>
    ELSE LET m == MinDocId(st, S)
         IN <<m>> \o TakeOrdered(st, S \ {m}, k - 1)

PullPageIdsIn(st, docIds, cp, limit) ==
    TakeOrdered(st, EligibleDocIdsIn(st, docIds, cp), limit)

SeqToSet(seq) ==
    { seq[i] : i \in 1..Len(seq) }

ComputePullOutcome(st, docIds, inCp, limit, checkpointPrecision) ==
    LET pageIds     == PullPageIdsIn(st, docIds, inCp, limit)
        nonEmpty    == Len(pageIds) > 0
        lastId      == IF nonEmpty THEN pageIds[Len(pageIds)] ELSE 0
        serverOutCp == IF nonEmpty
                       THEN [updatedAt |-> st[lastId].updatedAt, id |-> lastId]
                       ELSE inCp
        nextCp      == IF ~nonEmpty THEN inCp
                       ELSE IF checkpointPrecision = "Full"
                            THEN serverOutCp
                            ELSE [updatedAt |-> TruncMs(serverOutCp.updatedAt), id |-> serverOutCp.id]
        pageSet     == SeqToSet(pageIds)
        monoStepOk  == IF nonEmpty THEN CpGt(serverOutCp, inCp) ELSE serverOutCp = inCp
    IN [ pageIds     |-> pageIds,
         nonEmpty    |-> nonEmpty,
         serverOutCp |-> serverOutCp,
         nextCp      |-> nextCp,
         pageSet     |-> pageSet,
         monoStepOk  |-> monoStepOk ]

-----------------------------------------------------------------------------
(* Push transaction helpers (MutationResolver<TDocument>)                  *)
-----------------------------------------------------------------------------

IdleTxFor(docIds) ==
    [ stage        |-> "Idle",
      creates      |-> <<>>,
      updates      |-> <<>>,
      observedVer  |-> [d \in docIds |-> 0],
      stagedWrites |-> <<>>,
      stampedTs    |-> 0 ]

AuthDeniedTxFor(docIds, staged) ==
    [ stage        |-> "AuthDenied",
      creates      |-> <<>>,
      updates      |-> <<>>,
      observedVer  |-> [d \in docIds |-> 0],
      stagedWrites |-> staged,
      stampedTs    |-> 0 ]

RequiredWriteOps(creates, updates) ==
    (IF Len(creates) > 0 THEN {"Create"} ELSE {})
    \cup { IF updates[i].del THEN "Delete" ELSE "Update" : i \in 1..Len(updates) }

\* Simulate per-row authorization loop in ApplyChangesAsync when upfront batch auth is disabled:
\* creates are processed first, then updates. Returns the staged writes executed before
\* the first unauthorized operation fails.
PerRowStagedBeforeAuthFail(perms, creates, updates) ==
    LET createAuthOk == "Create" \in perms
        createsStaged == IF Len(creates) > 0 /\ createAuthOk
                         THEN [i \in 1..Len(creates) |-> creates[i].docId]
                         ELSE <<>>
    IN IF Len(creates) > 0 /\ ~createAuthOk
       THEN <<>>
       ELSE LET RECURSIVE ScanUpdates(_)
                ScanUpdates(idx) ==
                    IF idx > Len(updates)
                    THEN <<>>
                    ELSE LET op == IF updates[idx].del THEN "Delete" ELSE "Update"
                         IN IF op \in perms
                            THEN <<updates[idx].docId>> \o ScanUpdates(idx + 1)
                            ELSE <<>>
            IN createsStaged \o ScanUpdates(1)

\* Categorize a batch of push rows against the current store snapshot.
\* Mirrors MutationResolver<TDocument>.CategorizeDocumentsAsync.
CategorizeBatch(st, docIds, batch) ==
    LET rowIndices == 1..Len(batch)
        conflictIds ==
            { batch[i].docId : i \in
                { j \in rowIndices :
                    LET row == batch[j]
                        ex  == st[row.docId]
                    IN \/ (ex # NoDoc /\ (row.assumed = NoDoc \/ ClientDoc(ex) # row.assumed))
                       \/ (ex = NoDoc /\ row.assumed # NoDoc) } }
        storedConflictIds == { d \in conflictIds : st[d] # NoDoc }
        createsSeq == SelectSeq(batch, LAMBDA r : st[r.docId] = NoDoc /\ r.assumed = NoDoc)
        updatesSeq == SelectSeq(batch, LAMBDA r : st[r.docId] # NoDoc /\ ClientDoc(st[r.docId]) = r.assumed)
        obsVer     == [d \in docIds |-> CurrentVer(st[d])]
    IN [ conflictIds       |-> conflictIds,
         storedConflictIds |-> storedConflictIds,
         creates           |-> createsSeq,
         updates           |-> updatesSeq,
         observedVer       |-> obsVer ]

-----------------------------------------------------------------------------
(* Shared safety invariant predicates                                      *)
-----------------------------------------------------------------------------

NoUnauthorizedDisclosureHold(noReadClients, subInbox, unauthDisclosed, subScopeViolations) ==
    /\ unauthDisclosed = {}
    /\ subScopeViolations = {}
    /\ \A c \in noReadClients : subInbox[c] = <<>>

NoPartialBatchWriteHold(clients, pushTx) ==
    \A c \in clients :
        pushTx[c].stage = "AuthDenied" => pushTx[c].stagedWrites = <<>>

NoLostCommittedUpdateHold(docIds, store) ==
    \A d \in docIds :
        store[d] # NoDoc => store[d].baseVer = store[d].prevVer

NoSkippedDocumentAcrossTiesHold(pullClients, docIds, store, clientCp, pulledVer) ==
    \A c \in pullClients :
        \A d \in docIds :
            (store[d] # NoDoc /\ CpLeq([updatedAt |-> store[d].updatedAt, id |-> d], clientCp[c]))
            => pulledVer[c][d] = store[d].ver

=============================================================================
