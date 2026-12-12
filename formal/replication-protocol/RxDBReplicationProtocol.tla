----------------------- MODULE RxDBReplicationProtocol -----------------------
(***************************************************************************)
(* Formal TLA+ specification of the RxDBDotNet replication protocol.       *)
(*                                                                         *)
(* Grounded in the RxDBDotNet resolver and security architecture:          *)
(*   - QueryResolver<TDocument>.PullDocumentsAsync                         *)
(*       (UpdatedAt, Id) checkpoint pagination, tie-breaking, and          *)
(*       7-digit ReplicationCheckpointDateTime vs. millisecond-truncated   *)
(*       client-derived resume keys.                                       *)
(*   - MutationResolver<TDocument>.PushDocumentsAsync                      *)
(*       AuthorizeRead -> CategorizeDocumentsAsync ->                      *)
(*       AuthorizeBatchWrites -> ApplyChangesAsync -> SaveChangesAsync,    *)
(*       including multi-row mixed-operation batches (Create, Update,      *)
(*       SoftDelete) and client conflict-retry convergence.                *)
(*       Note: EnforceReadBeforeCategorize = TRUE and                      *)
(*       EnforceUpfrontBatchAuth = TRUE are enforced by MutationResolver   *)
(*       in src/; MutationResolver still stamps UpdatedAt before           *)
(*       SaveChangesAsync, so hosts must override UpdatedAt at commit time *)
(*       (or serialize commits) to satisfy TimestampMode = "AtCommit".     *)
(*   - SubscriptionResolver<TDocument>.DocumentChangedStream               *)
(*       Authorized, non-mutating, FIFO per-document topic filtering.      *)
(*       PushCommit models per-document filtering over a batch, matching   *)
(*       default SubscriptionResolver<TDocument>'s per-document filtering  *)
(*       over non-empty DocumentPullBulk payloads without mutating shared  *)
(*       broadcast bulks.                                                  *)
(*   - IDocumentService<TDocument> persistence contract boundaries         *)
(*       Optimistic concurrency control (OCC) vs. unprotected TOCTOU,      *)
(*       and commit-order timestamp assignment vs. pre-commit stamping.    *)
(*                                                                         *)
(* Verified safe settings live in Protocol.cfg.                            *)
(* Documented contract-boundary counterexamples live in Finding*.cfg.      *)
(***************************************************************************)

EXTENDS Naturals, Sequences, FiniteSets

CONSTANTS
    DocIds,                       \* Finite set of positive integer document IDs (ordered like GUID strings)
    PageSize,                     \* Pull batch limit (forcing interior boundaries inside UpdatedAt ties)
    MaxClock,                     \* Upper bound on monotonic server timestamp ticks
    EnforceReadBeforeCategorize,  \* TRUE (enforced by MutationResolver.PushDocumentsAsync): authorize Operation.Read before CategorizeDocumentsAsync
    EnforceUpfrontBatchAuth,      \* TRUE (enforced by MutationResolver.AuthorizeBatchWritesAsync): authorize all batch write ops before any IDocumentService write
    PersistenceMode,              \* "OCC" | "UnprotectedTOCTOU"
    TimestampMode,                \* "AtCommit" (host commit-order override) | "BeforeCommit" (MutationResolver pre-commit stamping)
    CheckpointPrecision           \* "Full" (7-digit ReplicationCheckpointDateTime) | "TruncatedMs" (client-truncated resume key)

ASSUME
    /\ DocIds = {1, 2, 3}
    /\ PageSize \in Nat \ {0}
    /\ MaxClock \in Nat /\ MaxClock >= 6
    /\ EnforceReadBeforeCategorize \in BOOLEAN
    /\ EnforceUpfrontBatchAuth \in BOOLEAN
    /\ PersistenceMode \in {"OCC", "UnprotectedTOCTOU"}
    /\ TimestampMode \in {"AtCommit", "BeforeCommit"}
    /\ CheckpointPrecision \in {"Full", "TruncatedMs"}

-----------------------------------------------------------------------------
(* Client profiles, topics, and helper operators                           *)
-----------------------------------------------------------------------------

Clients       == {"unauth", "reader", "creator", "writerA", "writerB"}
PullClients   == {"reader", "writerA", "writerB"}
WriterClients == {"writerA", "writerB"}
Subscribers   == {"reader", "writerA"}
Topics        == {"t1", "t2"}

\* Permission profiles modeled across distinct caller categories:
\*   unauth  : unauthenticated / missing Operation.Read
\*   reader  : read-only pull + topic-scoped subscription ("t1")
\*   creator : Read + Create (no Update / Delete) for mixed-batch auth boundary
\*   writerA : full Read + Create + Update + Delete + topic-scoped subscription ("t2")
\*   writerB : full Read + Create + Update + Delete
ClientPerms(c) ==
    CASE c = "unauth"  -> {}
      [] c = "reader"  -> {"Read"}
      [] c = "creator" -> {"Read", "Create"}
      [] c = "writerA" -> {"Read", "Create", "Update", "Delete"}
      [] c = "writerB" -> {"Read", "Create", "Update", "Delete"}

\* Per-subscriber topic/scope filter (modeled per document, matching default SubscriptionResolver's
\* per-document filtering over non-empty DocumentPullBulk payloads without mutating shared bulks)
ClientSubTopics(c) ==
    CASE c = "unauth"  -> {}
      [] c = "reader"  -> {"t1"}
      [] c = "creator" -> {}
      [] c = "writerA" -> {"t2"}
      [] c = "writerB" -> {}

\* Fixed topic assignment per document ID so topic filtering is exercised across commits
DocTopic(d) ==
    CASE d = 1 -> "t1"
      [] d = 2 -> "t2"
      [] d = 3 -> "t1"

\* Sub-millisecond tick granularity: 2 ticks per millisecond.
\* Odd timestamps represent sub-millisecond fractional digits (e.g. .0015000Z)
\* that truncate strictly downwards under 3-digit millisecond serialization.
SubTicksPerMs == 2
TruncMs(t) == (t \div SubTicksPerMs) * SubTicksPerMs

\* Sentinel representing absent document (null in C#)
NoDoc == [absent |-> TRUE]

ZeroCp == [updatedAt |-> 0, id |-> 0]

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

\* QueryResolver predicate: d.UpdatedAt > cp.UpdatedAt \/ (d.UpdatedAt == cp.UpdatedAt /\ d.Id > cp.Id)
DocAfterCp(st, d, cp) ==
    /\ st[d] # NoDoc
    /\ \/ st[d].updatedAt > cp.updatedAt
       \/ (st[d].updatedAt = cp.updatedAt /\ d > cp.id)

EligibleDocIds(st, cp) ==
    { d \in DocIds : DocAfterCp(st, d, cp) }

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

PullPageIds(st, cp, limit) ==
    TakeOrdered(st, EligibleDocIds(st, cp), limit)

SeqToSet(seq) ==
    { seq[i] : i \in 1..Len(seq) }

-----------------------------------------------------------------------------
(* Push transaction representation                                         *)
-----------------------------------------------------------------------------

IdleTx ==
    [ stage        |-> "Idle",
      creates      |-> <<>>,
      updates      |-> <<>>,
      observedVer  |-> [d \in DocIds |-> 0],
      stagedWrites |-> <<>>,
      stampedTs    |-> 0 ]

AuthDeniedTx(staged) ==
    [ stage        |-> "AuthDenied",
      creates      |-> <<>>,
      updates      |-> <<>>,
      observedVer  |-> [d \in DocIds |-> 0],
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

-----------------------------------------------------------------------------
(* State variables                                                         *)
-----------------------------------------------------------------------------

VARIABLES
    store,                    \* [DocIds -> ServerDoc \cup {NoDoc}] committed master store
    clock,                    \* Monotonic server timestamp counter
    pushTx,                   \* [Clients -> TxRecord] in-flight MutationResolver state
    clientCp,                 \* [PullClients -> Checkpoint] pulling client's stored checkpoint
    pullState,                \* [PullClients -> {"Pulling", "CaughtUp"}] pull loop status
    pulledVer,                \* [PullClients -> [DocIds -> Nat]] highest version received via Pull
    clientLocal,              \* [PullClients -> [DocIds -> ClientDoc \cup {NoDoc}]] replicated copy
    creatorDoc1,              \* Creator's bootstrapped local copy of doc 1 (cleared once probe completes)
    subInbox,                 \* [Clients -> Seq(SUBSET SubDoc)] FIFO DocumentPullBulk stream per subscriber
    unauthDisclosed,          \* SUBSET (Clients \X DocIds \X Nat) stored docs leaked to no-Read caller
    subScopeViolations,       \* SUBSET (Clients \X DocIds \X Topics) out-of-scope subscription deliveries
    writerBTarget,            \* 1 (same-doc race + soft delete) or 2 (disjoint-doc commit race)
    writeGoalDone,            \* [WriterClients -> BOOLEAN] writer completed its committed push
    unauthProbed,             \* BOOLEAN: unauthenticated Push conflict probe executed (Pull/Subscribe exclude unauth statically)
    creatorPushDone,          \* BOOLEAN: creator mixed-batch auth test executed
    checkpointMonotonicityOk, \* BOOLEAN: server PullDocumentsAsync monotonicity contract
    pullRedeliveryToggle      \* BOOLEAN: toggles only on non-advancing truncated pull re-delivery (keeps WF_vars(Next) live without bloating Protocol.cfg)

vars == <<
    store, clock, pushTx, clientCp, pullState, pulledVer, clientLocal,
    creatorDoc1, subInbox, unauthDisclosed, subScopeViolations,
    writerBTarget, writeGoalDone, unauthProbed, creatorPushDone,
    checkpointMonotonicityOk, pullRedeliveryToggle
>>

-----------------------------------------------------------------------------
(* Type invariant                                                          *)
-----------------------------------------------------------------------------

ServerDocType ==
    [ ver       : 1..4,
      baseVer   : 0..4,
      prevVer   : 0..4,
      val       : 1..3,
      isDeleted : BOOLEAN,
      updatedAt : 1..MaxClock,
      topic     : Topics ]

ClientDocType ==
    [ ver       : 1..4,
      val       : 1..3,
      isDeleted : BOOLEAN ]

CheckpointType ==
    [ updatedAt : 0..MaxClock,
      id        : {0} \cup DocIds ]

SubDocType ==
    [ id        : DocIds,
      ver       : 1..4,
      val       : 1..3,
      isDeleted : BOOLEAN,
      topic     : Topics ]

PushRowType ==
    [ docId   : DocIds,
      assumed : ClientDocType \cup {NoDoc},
      newVal  : 1..3,
      del     : BOOLEAN ]

TxStageType == {"Idle", "Categorized", "Applied", "AuthDenied"}

TypeOK ==
    /\ store \in [DocIds -> ServerDocType \cup {NoDoc}]
    /\ clock \in 3..MaxClock
    /\ \A c \in Clients :
           /\ pushTx[c].stage \in TxStageType
           /\ \A i \in 1..Len(pushTx[c].creates) : pushTx[c].creates[i] \in PushRowType
           /\ \A i \in 1..Len(pushTx[c].updates) : pushTx[c].updates[i] \in PushRowType
           /\ pushTx[c].observedVer \in [DocIds -> 0..4]
           /\ \A i \in 1..Len(pushTx[c].stagedWrites) : pushTx[c].stagedWrites[i] \in DocIds
           /\ pushTx[c].stampedTs \in 0..MaxClock
    /\ clientCp \in [PullClients -> CheckpointType]
    /\ pullState \in [PullClients -> {"Pulling", "CaughtUp"}]
    /\ pulledVer \in [PullClients -> [DocIds -> 0..4]]
    /\ clientLocal \in [PullClients -> [DocIds -> ClientDocType \cup {NoDoc}]]
    /\ creatorDoc1 \in ClientDocType \cup {NoDoc}
    /\ \A c \in Clients :
           /\ Len(subInbox[c]) <= 2
           /\ \A i \in 1..Len(subInbox[c]) : subInbox[c][i] \subseteq SubDocType
    /\ unauthDisclosed \subseteq (Clients \X DocIds \X (1..4))
    /\ subScopeViolations \subseteq (Clients \X DocIds \X Topics)
    /\ writerBTarget \in {1, 2}
    /\ writeGoalDone \in [WriterClients -> BOOLEAN]
    /\ unauthProbed \in BOOLEAN
    /\ creatorPushDone \in BOOLEAN
    /\ checkpointMonotonicityOk \in BOOLEAN
    /\ pullRedeliveryToggle \in BOOLEAN

-----------------------------------------------------------------------------
(* Initial state                                                           *)
(*                                                                         *)
(* Seed documents 1 and 2 at the EXACT same sub-millisecond timestamp (3), *)
(* forcing interior pagination boundaries inside a tie group when          *)
(* PageSize = 1 and exercising sub-millisecond precision (TruncMs(3) = 2). *)
(* Document 3 starts absent so Create operations are exercised cleanly.    *)
-----------------------------------------------------------------------------

Init ==
    LET seedDoc1 == [ver |-> 1, baseVer |-> 0, prevVer |-> 0, val |-> 1, isDeleted |-> FALSE, updatedAt |-> 3, topic |-> "t1"]
        seedDoc2 == [ver |-> 1, baseVer |-> 0, prevVer |-> 0, val |-> 1, isDeleted |-> FALSE, updatedAt |-> 3, topic |-> "t2"]
        seedCp   == [updatedAt |-> 3, id |-> 2]
    IN
    /\ store = [ d \in DocIds |->
           IF d = 1 THEN seedDoc1
           ELSE IF d = 2 THEN seedDoc2
           ELSE NoDoc ]
    /\ clock = 3
    /\ pushTx = [c \in Clients |-> IdleTx]
    \* reader starts at ZeroCp (0, 0) to paginate from scratch across the exact (3, 1)/(3, 2) tie;
    \* writers start synchronized with the initial seeded snapshot so they can immediately
    \* perform concurrent edits and then pull/converge on subsequent mutations.
    /\ clientCp = [c \in PullClients |-> IF c = "reader" THEN ZeroCp ELSE seedCp]
    /\ pullState = [c \in PullClients |-> IF c = "reader" THEN "Pulling" ELSE "CaughtUp"]
    /\ pulledVer = [c \in PullClients |->
           [d \in DocIds |-> IF c = "reader" \/ d = 3 THEN 0 ELSE 1]]
    /\ clientLocal = [c \in PullClients |->
           [d \in DocIds |->
               IF c = "reader" THEN NoDoc
               ELSE IF d = 1 THEN ClientDoc(seedDoc1)
               ELSE IF d = 2 THEN ClientDoc(seedDoc2)
               ELSE NoDoc]]
    /\ creatorDoc1 = ClientDoc(seedDoc1)
    /\ subInbox = [c \in Clients |-> <<>>]
    /\ unauthDisclosed = {}
    /\ subScopeViolations = {}
    /\ writerBTarget \in {1, 2}
    /\ writeGoalDone = [w \in WriterClients |-> FALSE]
    /\ unauthProbed = FALSE
    /\ creatorPushDone = FALSE
    /\ checkpointMonotonicityOk = TRUE
    /\ pullRedeliveryToggle = FALSE

-----------------------------------------------------------------------------
(* Actions: Unauthenticated Push conflict probe                            *)
-----------------------------------------------------------------------------

\* Unauthenticated caller probes Push with assumedMasterState = null against
\* existing doc 1 (Pull and Subscribe exclude "unauth" statically via
\* PullClients/Subscribers and "Read" \in ClientPerms, reflecting
\* GraphQLBuilderExtensions.AddReadAuthorizationIfNecessary):
\*   - EnforceReadBeforeCategorize = TRUE  -> enforced in MutationResolver: denied upfront with zero disclosure.
\*   - EnforceReadBeforeCategorize = FALSE -> relaxed boundary (FindingConflictLeak.cfg): CategorizeDocumentsAsync returns stored doc 1.
UnauthSecurityProbe ==
    /\ ~unauthProbed
    /\ pushTx["unauth"].stage = "Idle"
    /\ "Read" \notin ClientPerms("unauth")
    /\ unauthProbed' = TRUE
    /\ IF EnforceReadBeforeCategorize
       THEN /\ pushTx' = [pushTx EXCEPT !["unauth"] = AuthDeniedTx(<<>>)]
            /\ UNCHANGED unauthDisclosed
       ELSE /\ pushTx' = [pushTx EXCEPT !["unauth"] = IdleTx]
            /\ unauthDisclosed' =
                   IF store[1] # NoDoc
                   THEN unauthDisclosed \cup {<<"unauth", 1, store[1].ver>>}
                   ELSE unauthDisclosed
    /\ UNCHANGED <<store, clock, clientCp, pullState, pulledVer, clientLocal,
                   creatorDoc1, subInbox, subScopeViolations, writerBTarget,
                   writeGoalDone, creatorPushDone, checkpointMonotonicityOk,
                   pullRedeliveryToggle>>

-----------------------------------------------------------------------------
(* Actions: Authorized Pull                                                *)
-----------------------------------------------------------------------------

ClientPull(c) ==
    /\ c \in PullClients
    /\ "Read" \in ClientPerms(c)
    /\ (pullState[c] = "Pulling" \/ EligibleDocIds(store, clientCp[c]) # {})
    /\ LET inCp        == clientCp[c]
           pageIds     == PullPageIds(store, inCp, PageSize)
           nonEmpty    == Len(pageIds) > 0
           lastId      == IF nonEmpty THEN pageIds[Len(pageIds)] ELSE 0
           serverOutCp == IF nonEmpty
                          THEN [updatedAt |-> store[lastId].updatedAt, id |-> lastId]
                          ELSE inCp
           nextCp      == IF ~nonEmpty THEN inCp
                          ELSE IF CheckpointPrecision = "Full"
                               THEN serverOutCp
                               ELSE [updatedAt |-> TruncMs(serverOutCp.updatedAt), id |-> serverOutCp.id]
           pageSet     == SeqToSet(pageIds)
           monoStepOk  == IF nonEmpty THEN CpGt(serverOutCp, inCp) ELSE serverOutCp = inCp
       IN
           /\ clientCp' = [clientCp EXCEPT ![c] = nextCp]
           /\ pullState' = [pullState EXCEPT ![c] = IF nonEmpty THEN "Pulling" ELSE "CaughtUp"]
           /\ pulledVer' = [pulledVer EXCEPT ![c] =
                  [d \in DocIds |->
                      IF d \in pageSet /\ store[d].ver > pulledVer[c][d]
                      THEN store[d].ver
                      ELSE pulledVer[c][d]]]
           /\ clientLocal' = [clientLocal EXCEPT ![c] =
                  [d \in DocIds |->
                      IF d \in pageSet /\ store[d].ver >= LocalVer(clientLocal[c][d])
                      THEN ClientDoc(store[d])
                      ELSE clientLocal[c][d]]]
           /\ checkpointMonotonicityOk' = (checkpointMonotonicityOk /\ monoStepOk)
           \* Toggle observable RPC parity on non-advancing truncated re-delivery so
           \* <<ClientPull(c)>>_vars stays strictly non-stuttering under WF_vars(Next).
           \* Under CheckpointPrecision = "Full", nonEmpty => nextCp # inCp, so this
           \* bit stays FALSE in every reachable state of Protocol.cfg (zero overhead).
           /\ pullRedeliveryToggle' =
                  IF nonEmpty /\ nextCp = inCp
                  THEN ~pullRedeliveryToggle
                  ELSE pullRedeliveryToggle
    /\ UNCHANGED <<store, clock, pushTx, creatorDoc1, subInbox,
                   unauthDisclosed, subScopeViolations, writerBTarget,
                   writeGoalDone, unauthProbed, creatorPushDone>>

-----------------------------------------------------------------------------
(* Actions: Push pipeline (AuthorizeRead -> Categorize -> Apply -> Commit) *)
-----------------------------------------------------------------------------

\* Categorize a batch of push rows against the current store snapshot.
\* Mirrors MutationResolver<TDocument>.CategorizeDocumentsAsync.
CategorizeResult(batch) ==
    LET rowIndices == 1..Len(batch)
        conflictIds ==
            { batch[i].docId : i \in
                { j \in rowIndices :
                    LET row == batch[j]
                        ex  == store[row.docId]
                    IN \/ (ex # NoDoc /\ (row.assumed = NoDoc \/ ClientDoc(ex) # row.assumed))
                       \/ (ex = NoDoc /\ row.assumed # NoDoc) } }
        storedConflictIds == { d \in conflictIds : store[d] # NoDoc }
        createsSeq == SelectSeq(batch, LAMBDA r : store[r.docId] = NoDoc /\ r.assumed = NoDoc)
        updatesSeq == SelectSeq(batch, LAMBDA r : store[r.docId] # NoDoc /\ ClientDoc(store[r.docId]) = r.assumed)
        obsVer     == [d \in DocIds |-> CurrentVer(store[d])]
    IN [ conflictIds       |-> conflictIds,
         storedConflictIds |-> storedConflictIds,
         creates           |-> createsSeq,
         updates           |-> updatesSeq,
         observedVer       |-> obsVer ]

\* Creator submits mixed-operation batch [Create(3), SoftDelete(1)].
\* Creator has Read + Create, but NOT Delete.
CreatorPushStart ==
    /\ ~creatorPushDone
    /\ creatorDoc1 # NoDoc
    /\ pushTx["creator"].stage = "Idle"
    /\ LET batch == << [docId |-> 3, assumed |-> NoDoc, newVal |-> 2, del |-> FALSE],
                       [docId |-> 1, assumed |-> creatorDoc1, newVal |-> 2, del |-> TRUE] >>
           cat   == CategorizeResult(batch)
       IN IF cat.conflictIds # {}
          THEN \* If doc 3 already exists (writerA created it), close probe cleanly;
               \* otherwise update creatorDoc1 from conflict and retry against fresh doc 1.
               /\ pushTx' = [pushTx EXCEPT !["creator"] = IdleTx]
               /\ IF store[3] # NoDoc
                  THEN /\ creatorPushDone' = TRUE
                       /\ creatorDoc1' = NoDoc
                  ELSE /\ creatorPushDone' = FALSE
                       /\ creatorDoc1' = ClientDoc(store[1])
          ELSE /\ pushTx' = [pushTx EXCEPT !["creator"] =
                      [ stage        |-> "Categorized",
                        creates      |-> cat.creates,
                        updates      |-> cat.updates,
                        observedVer  |-> cat.observedVer,
                        stagedWrites |-> <<>>,
                        stampedTs    |-> 0 ]]
               /\ creatorPushDone' = FALSE
               /\ creatorDoc1' = NoDoc
    /\ UNCHANGED <<store, clock, clientCp, pullState, pulledVer, clientLocal,
                   subInbox, unauthDisclosed, subScopeViolations,
                   writerBTarget, writeGoalDone, unauthProbed,
                   checkpointMonotonicityOk, pullRedeliveryToggle>>

\* Authorized writers submit real protocol batches:
\*   writerA: multi-row atomic batch [Create(3), Update(1)] (creates a dynamic timestamp tie)
\*   writerB: SoftDelete(1) when writerBTarget = 1 (same-doc concurrency & conflict retry),
\*            or Update(2) when writerBTarget = 2 (disjoint-doc commit ordering & topic t2)
WriterBatch(w) ==
    IF w = "writerA"
    THEN << [docId |-> 3, assumed |-> NoDoc, newVal |-> 2, del |-> FALSE],
            [docId |-> 1, assumed |-> clientLocal["writerA"][1], newVal |-> 2, del |-> FALSE] >>
    ELSE IF writerBTarget = 1
         THEN << [docId |-> 1, assumed |-> clientLocal["writerB"][1], newVal |-> 3, del |-> TRUE] >>
         ELSE << [docId |-> 2, assumed |-> clientLocal["writerB"][2], newVal |-> 3, del |-> FALSE] >>

WriterReadyToPush(w) ==
    IF w = "writerA"
    THEN clientLocal["writerA"][1] # NoDoc
    ELSE clientLocal["writerB"][writerBTarget] # NoDoc

WriterPushStart(w) ==
    /\ w \in WriterClients
    /\ ~writeGoalDone[w]
    /\ WriterReadyToPush(w)
    /\ pushTx[w].stage = "Idle"
    /\ LET batch == WriterBatch(w)
           cat   == CategorizeResult(batch)
       IN IF cat.conflictIds # {}
          THEN \* Return conflicts to writer; writer updates local copy and retries
               /\ pushTx' = [pushTx EXCEPT ![w] = IdleTx]
               /\ clientLocal' = [clientLocal EXCEPT ![w] =
                      [d \in DocIds |->
                          IF d \in cat.storedConflictIds /\ store[d].ver >= LocalVer(clientLocal[w][d])
                          THEN ClientDoc(store[d])
                          ELSE clientLocal[w][d]]]
          ELSE /\ pushTx' = [pushTx EXCEPT ![w] =
                      [ stage        |-> "Categorized",
                        creates      |-> cat.creates,
                        updates      |-> cat.updates,
                        observedVer  |-> cat.observedVer,
                        stagedWrites |-> <<>>,
                        stampedTs    |-> 0 ]]
               /\ UNCHANGED clientLocal
    /\ UNCHANGED <<store, clock, clientCp, pullState, pulledVer, creatorDoc1,
                   subInbox, unauthDisclosed, subScopeViolations,
                   writerBTarget, writeGoalDone, unauthProbed, creatorPushDone,
                   checkpointMonotonicityOk, pullRedeliveryToggle>>

\* Step 2 of Push: ApplyChangesAsync (authorize writes, stage IDocumentService mutations,
\* and stamp UpdatedAt before commit under TimestampMode = "BeforeCommit", matching current main).
PushApply(c) ==
    /\ pushTx[c].stage = "Categorized"
    /\ LET tx        == pushTx[c]
           reqOps    == RequiredWriteOps(tx.creates, tx.updates)
           authOk    == reqOps \subseteq ClientPerms(c)
           allStaged == [i \in 1..Len(tx.creates) |-> tx.creates[i].docId]
                        \o [i \in 1..Len(tx.updates) |-> tx.updates[i].docId]
       IN IF ~authOk
          THEN LET partialStaged ==
                       IF EnforceUpfrontBatchAuth
                       THEN <<>>
                       ELSE PerRowStagedBeforeAuthFail(ClientPerms(c), tx.creates, tx.updates)
               IN /\ pushTx' = [pushTx EXCEPT ![c] = AuthDeniedTx(partialStaged)]
                  /\ creatorPushDone' = IF c = "creator" THEN TRUE ELSE creatorPushDone
                  /\ UNCHANGED clock
          ELSE /\ IF TimestampMode = "BeforeCommit"
                  THEN /\ clock < MaxClock
                       /\ clock' = clock + 1
                       /\ pushTx' = [pushTx EXCEPT ![c] =
                              [ @ EXCEPT !.stage        = "Applied",
                                         !.stagedWrites = allStaged,
                                         !.stampedTs    = clock + 1 ]]
                  ELSE /\ UNCHANGED clock
                       /\ pushTx' = [pushTx EXCEPT ![c] =
                              [ @ EXCEPT !.stage        = "Applied",
                                         !.stagedWrites = allStaged,
                                         !.stampedTs    = 0 ]]
               /\ UNCHANGED creatorPushDone
    /\ UNCHANGED <<store, clientCp, pullState, pulledVer, clientLocal,
                   creatorDoc1, subInbox, unauthDisclosed, subScopeViolations,
                   writerBTarget, writeGoalDone, unauthProbed,
                   checkpointMonotonicityOk, pullRedeliveryToggle>>

\* Step 3 of Push: SaveChangesAsync (atomic transaction commit + FIFO subscription publish).
\* Under PersistenceMode = "OCC", verifies store versions still match Categorize snapshot;
\* on mismatch, rolls back and returns current server documents as conflicts for retry.
\* Under PersistenceMode = "UnprotectedTOCTOU", overwrites without re-checking versions.
PushCommit(c) ==
    /\ pushTx[c].stage = "Applied"
    /\ LET tx          == pushTx[c]
           rows        == tx.creates \o tx.updates
           touchedIds  == SeqToSet(tx.stagedWrites)
           occConflict == { d \in touchedIds : CurrentVer(store[d]) # tx.observedVer[d] }
       IN IF PersistenceMode = "OCC" /\ occConflict # {}
          THEN \* Optimistic concurrency conflict: abort commit with zero store mutation and return conflicts
               LET existingConflicts == { d \in occConflict : store[d] # NoDoc }
               IN /\ pushTx' = [pushTx EXCEPT ![c] = IdleTx]
                  /\ clientLocal' = IF c \in PullClients
                                    THEN [clientLocal EXCEPT ![c] =
                                            [d \in DocIds |->
                                                IF d \in existingConflicts /\ store[d].ver >= LocalVer(clientLocal[c][d])
                                                THEN ClientDoc(store[d])
                                                ELSE clientLocal[c][d]]]
                                    ELSE clientLocal
                  /\ UNCHANGED <<store, clock, subInbox, writeGoalDone>>
          ELSE \* Commit all rows in the batch atomically
               LET commitTs == IF TimestampMode = "AtCommit" THEN clock + 1 ELSE tx.stampedTs
                   newStore ==
                       [d \in DocIds |->
                           IF d \notin touchedIds
                           THEN store[d]
                           ELSE LET rowIdx == CHOOSE i \in 1..Len(rows) : rows[i].docId = d
                                    row    == rows[rowIdx]
                                    pVer   == CurrentVer(store[d])
                                IN [ ver       |-> pVer + 1,
                                     baseVer   |-> tx.observedVer[d],
                                     prevVer   |-> pVer,
                                     val       |-> row.newVal,
                                     isDeleted |-> row.del,
                                     updatedAt |-> commitTs,
                                     topic     |-> DocTopic(d) ]]
                   batchPayload ==
                       { [ id        |-> d,
                           ver       |-> newStore[d].ver,
                           val       |-> newStore[d].val,
                           isDeleted |-> newStore[d].isDeleted,
                           topic     |-> newStore[d].topic ] : d \in touchedIds }
               IN /\ (TimestampMode = "AtCommit" => clock < MaxClock)
                  /\ clock' = IF TimestampMode = "AtCommit" THEN clock + 1 ELSE clock
                  /\ store' = newStore
                  /\ pushTx' = [pushTx EXCEPT ![c] = IdleTx]
                  /\ writeGoalDone' = IF c \in WriterClients
                                      THEN [writeGoalDone EXCEPT ![c] = TRUE]
                                      ELSE writeGoalDone
                  /\ subInbox' = [s \in Clients |->
                         IF s \in Subscribers /\ "Read" \in ClientPerms(s)
                            /\ \E ev \in batchPayload : ev.topic \in ClientSubTopics(s)
                         THEN Append(subInbox[s],
                                     { ev \in batchPayload : ev.topic \in ClientSubTopics(s) })
                         ELSE subInbox[s]]
                  /\ UNCHANGED clientLocal
    /\ UNCHANGED <<clientCp, pullState, pulledVer, creatorDoc1,
                   unauthDisclosed, subScopeViolations, writerBTarget,
                   unauthProbed, creatorPushDone, checkpointMonotonicityOk,
                   pullRedeliveryToggle>>

-----------------------------------------------------------------------------
(* Actions: Live Subscription stream delivery (non-mutating FIFO)          *)
-----------------------------------------------------------------------------

DeliverSubscription(c) ==
    /\ c \in Subscribers
    /\ "Read" \in ClientPerms(c)
    /\ Len(subInbox[c]) > 0
    /\ LET batchEv == Head(subInbox[c])
           badEvs  == { <<c, ev.id, ev.topic>> : ev \in
                          { e \in batchEv : e.topic \notin ClientSubTopics(c) } }
       IN /\ subInbox' = [subInbox EXCEPT ![c] = Tail(@)]
          /\ subScopeViolations' = subScopeViolations \cup badEvs
          /\ clientLocal' = [clientLocal EXCEPT ![c] =
                 [d \in DocIds |->
                     IF \E ev \in batchEv : ev.id = d /\ ev.ver >= LocalVer(clientLocal[c][d])
                     THEN LET ev == CHOOSE e \in batchEv : e.id = d
                          IN [ver |-> ev.ver, val |-> ev.val, isDeleted |-> ev.isDeleted]
                     ELSE clientLocal[c][d]]]
    /\ UNCHANGED <<store, clock, pushTx, clientCp, pullState, pulledVer,
                   creatorDoc1, unauthDisclosed, writerBTarget, writeGoalDone,
                   unauthProbed, creatorPushDone, checkpointMonotonicityOk,
                   pullRedeliveryToggle>>

-----------------------------------------------------------------------------
(* Quiescence (enabled ONLY once every protocol obligation is satisfied)   *)
-----------------------------------------------------------------------------

AllDone ==
    /\ unauthProbed
    /\ creatorPushDone
    /\ \A w \in WriterClients : writeGoalDone[w] /\ pushTx[w].stage = "Idle"
    /\ \A c \in PullClients :
           pullState[c] = "CaughtUp" /\ EligibleDocIds(store, clientCp[c]) = {}
    /\ \A c \in Subscribers : Len(subInbox[c]) = 0

QuiescentStutter ==
    /\ AllDone
    /\ UNCHANGED vars

-----------------------------------------------------------------------------
(* Next-state relation and specification with weak fairness                *)
-----------------------------------------------------------------------------

Next ==
    \/ UnauthSecurityProbe
    \/ CreatorPushStart
    \/ \E w \in WriterClients : WriterPushStart(w)
    \/ \E c \in Clients : PushApply(c)
    \/ \E c \in Clients : PushCommit(c)
    \/ \E c \in PullClients : ClientPull(c)
    \/ \E c \in Subscribers : DeliverSubscription(c)
    \/ QuiescentStutter

\* Weak fairness on Next ensures that as long as any non-stuttering protocol
\* step remains enabled (before AllDone), the protocol makes progress.
\* Every non-stuttering step in the safe configuration can fire only finitely
\* many times, so no enabled obligation can be starved indefinitely.
Fairness == WF_vars(Next)

Spec == Init /\ [][Next]_vars /\ Fairness

-----------------------------------------------------------------------------
(* Safety Invariants                                                       *)
-----------------------------------------------------------------------------

\* 1. Callers lacking Operation.Read never receive stored server documents
\*    (via pull, push conflict payloads, or subscriptions), and authorized
\*    subscribers only ever receive events matching their subscribed topics.
NoUnauthorizedDisclosure ==
    /\ unauthDisclosed = {}
    /\ subScopeViolations = {}
    /\ \A c \in Clients :
           "Read" \notin ClientPerms(c) => subInbox[c] = <<>>

\* 2. Any push batch that fails write authorization invokes zero mutating
\*    IDocumentService<TDocument> calls.
NoPartialBatchWrite ==
    \A c \in Clients :
        pushTx[c].stage = "AuthDenied" => pushTx[c].stagedWrites = <<>>

\* 3. Under OCC / serialized persistence, no concurrent push silently overwrites
\*    a committed version different from the version it categorized against.
NoLostCommittedUpdate ==
    \A d \in DocIds :
        store[d] # NoDoc => store[d].baseVer = store[d].prevVer

\* 4. Every non-empty server PullDocumentsAsync response strictly advances
\*    (UpdatedAt, Id), and every empty response echoes the checkpoint unchanged.
CheckpointMonotonicity ==
    checkpointMonotonicityOk

\* 5. Pulling across exact UpdatedAt tie groups spanning multiple pages delivers
\*    every committed document at or behind the client's checkpoint without skips.
NoSkippedDocumentAcrossTies ==
    \A c \in PullClients :
        \A d \in DocIds :
            (store[d] # NoDoc /\ CpLeq([updatedAt |-> store[d].updatedAt, id |-> d], clientCp[c]))
            => pulledVer[c][d] = store[d].ver

-----------------------------------------------------------------------------
(* Liveness Properties (checked under weak fairness)                       *)
-----------------------------------------------------------------------------

ClientConverged(c) ==
    \A d \in DocIds :
        IF store[d] = NoDoc
        THEN clientLocal[c][d] = NoDoc
        ELSE /\ clientLocal[c][d] # NoDoc
             /\ clientLocal[c][d].ver = store[d].ver
             /\ clientLocal[c][d].val = store[d].val
             /\ clientLocal[c][d].isDeleted = store[d].isDeleted

\* Every pulling client's checkpoint iteration terminates over a quiescent store
\* (never infinitely re-delivering boundary documents).
EventualPullTermination ==
    <>[](\A c \in PullClients : pullState[c] = "CaughtUp")

\* Concurrent authorized clients retrying push conflicts finish their writes and
\* converge to the authoritative server master state.
EventualClientConvergence ==
    <>[](\A w \in WriterClients :
            /\ writeGoalDone[w]
            /\ pushTx[w].stage = "Idle"
         /\ \A c \in PullClients :
            ClientConverged(c))

=============================================================================
