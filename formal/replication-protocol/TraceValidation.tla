-------------------------- MODULE TraceValidation --------------------------
(***************************************************************************)
(* TLC trace validation wrapper for Ziptility/RxDBDotNet.                  *)
(*                                                                         *)
(* Replays deterministic NDJSON traces captured from live RxDBDotNet and   *)
(* RxDBDotNet.SqlServer executions against the shared protocol transition  *)
(* operators and safety invariants in RxDBReplicationCore.tla.             *)
(*                                                                         *)
(* Usage: invoke `rxdb-verify tla-trace` (`tools/rxdb-verify/`), which     *)
(* translates an NDJSON trace into TraceData.tla in a temporary workspace  *)
(* alongside RxDBReplicationCore.tla, TraceValidation.tla, and             *)
(* TraceValidation.cfg, then executes pinned TLC with CHECK_DEADLOCK TRUE. *)
(*                                                                         *)
(* A trace is accepted ONLY if:                                            *)
(*   1. Every event matches a legal protocol transition (no deadlock);     *)
(*   2. Every safety invariant holds in every visited state;               *)
(*   3. TraceReachedEnd holds (pc reaches Len(Trace) + 1).                 *)
(***************************************************************************)

EXTENDS Naturals, Sequences, FiniteSets, RxDBReplicationCore, TraceData

VARIABLES
    pc,                       \* 1..(Len(Trace) + 1) current event cursor
    store,                    \* [DocIds -> TraceServerDoc \cup {NoDoc}]
    clock,                    \* Monotonic server timestamp counter
    pushTx,                   \* [Clients -> TxRecord]
    clientCp,                 \* [PullClients -> Checkpoint]
    pullState,                \* [PullClients -> {"Pulling", "CaughtUp"}]
    pulledVer,                \* [PullClients -> [DocIds -> 0..MaxVer]]
    clientLocal,              \* [PullClients -> [DocIds -> ClientDoc \cup {NoDoc}]]
    subInbox,                 \* [Clients -> Seq(SUBSET TraceSubDoc)]
    unauthDisclosed,          \* SUBSET (Clients \X DocIds \X (0..MaxVer))
    subScopeViolations,       \* SUBSET (Clients \X DocIds \X (Topics \cup {""}))
    checkpointMonotonicityOk, \* BOOLEAN
    openUncommittedTx,        \* [DocIds -> 0..MaxClock] active uncommitted RCSI writes
    rcsiHiddenIds             \* SUBSET DocIds committed after an earlier open tx

traceVars == <<
    pc, store, clock, pushTx, clientCp, pullState, pulledVer, clientLocal,
    subInbox, unauthDisclosed, subScopeViolations, checkpointMonotonicityOk,
    openUncommittedTx, rcsiHiddenIds
>>

-----------------------------------------------------------------------------
(* Type invariant                                                          *)
-----------------------------------------------------------------------------

TraceServerDocType ==
    [ ver       : 1..MaxVer,
      baseVer   : 0..MaxVer,
      prevVer   : 0..MaxVer,
      val       : 0..MaxVal,
      isDeleted : BOOLEAN,
      updatedAt : 1..MaxClock,
      topics    : SUBSET Topics ]

TraceClientDocType ==
    [ ver       : 1..MaxVer,
      val       : 0..MaxVal,
      isDeleted : BOOLEAN ]

TraceCheckpointType ==
    [ updatedAt : 0..MaxClock,
      id        : {0} \cup DocIds ]

TraceSubDocType ==
    [ id        : DocIds,
      ver       : 1..MaxVer,
      val       : 0..MaxVal,
      isDeleted : BOOLEAN,
      topics    : SUBSET Topics ]

TracePushRowType ==
    [ docId   : DocIds,
      assumed : TraceClientDocType \cup {NoDoc},
      newVal  : 0..MaxVal,
      del     : BOOLEAN,
      topics  : SUBSET Topics ]

TraceTxStageType == {"Idle", "Categorized", "Applied", "AuthDenied"}

TraceTypeOK ==
    /\ pc \in 1..(Len(Trace) + 1)
    /\ store \in [DocIds -> TraceServerDocType \cup {NoDoc}]
    /\ clock \in 0..MaxClock
    /\ \A c \in Clients :
           /\ pushTx[c].stage \in TraceTxStageType
           /\ \A i \in 1..Len(pushTx[c].creates) : pushTx[c].creates[i] \in TracePushRowType
           /\ \A i \in 1..Len(pushTx[c].updates) : pushTx[c].updates[i] \in TracePushRowType
           /\ pushTx[c].observedVer \in [DocIds -> 0..MaxVer]
           /\ \A i \in 1..Len(pushTx[c].stagedWrites) : pushTx[c].stagedWrites[i] \in DocIds
           /\ pushTx[c].stampedTs \in 0..MaxClock
    /\ clientCp \in [PullClients -> TraceCheckpointType]
    /\ pullState \in [PullClients -> {"Pulling", "CaughtUp"}]
    /\ pulledVer \in [PullClients -> [DocIds -> 0..MaxVer]]
    /\ clientLocal \in [PullClients -> [DocIds -> TraceClientDocType \cup {NoDoc}]]
    /\ \A c \in Clients :
           \A i \in 1..Len(subInbox[c]) : subInbox[c][i] \subseteq TraceSubDocType
    /\ unauthDisclosed \subseteq (Clients \X DocIds \X (0..MaxVer))
    /\ subScopeViolations \subseteq (Clients \X DocIds \X (Topics \cup {""}))
    /\ checkpointMonotonicityOk \in BOOLEAN
    /\ openUncommittedTx \in [DocIds -> 0..MaxClock]
    /\ rcsiHiddenIds \subseteq DocIds

-----------------------------------------------------------------------------
(* Subscription matching helpers                                           *)
-----------------------------------------------------------------------------

MatchesSub(s, docTopics) ==
    IF ClientSubUnfiltered(s)
    THEN TRUE
    ELSE (docTopics \cap ClientSubTopics(s)) # {}

RECURSIVE EnqueuePerDocEvents(_, _, _, _)
EnqueuePerDocEvents(q, s, st, stagedSeq) ==
    IF Len(stagedSeq) = 0
    THEN q
    ELSE LET d     == Head(stagedSeq)
             doc   == st[d]
             evDoc == [ id        |-> d,
                        ver       |-> doc.ver,
                        val       |-> doc.val,
                        isDeleted |-> doc.isDeleted,
                        topics    |-> doc.topics ]
             qNext == IF MatchesSub(s, doc.topics)
                      THEN Append(q, {evDoc})
                      ELSE q
         IN EnqueuePerDocEvents(qNext, s, st, Tail(stagedSeq))

-----------------------------------------------------------------------------
(* Initial state                                                           *)
-----------------------------------------------------------------------------

TraceInit ==
    /\ pc = 1
    /\ store = InitStore
    /\ clock = InitClock
    /\ pushTx = [c \in Clients |-> IdleTxFor(DocIds)]
    /\ clientCp = InitClientCp
    /\ pullState = [c \in PullClients |-> "Pulling"]
    /\ pulledVer = InitPulledVer
    /\ clientLocal = InitClientLocal
    /\ subInbox = [c \in Clients |-> <<>>]
    /\ unauthDisclosed = {}
    /\ subScopeViolations = {}
    /\ checkpointMonotonicityOk = TRUE
    /\ openUncommittedTx = [d \in DocIds |-> 0]
    /\ rcsiHiddenIds = {}

-----------------------------------------------------------------------------
(* Recorded event transitions                                              *)
-----------------------------------------------------------------------------

TracePull(ev) ==
    LET c           == ev.client
        visibleIds  == DocIds \ rcsiHiddenIds
        inCp        == ev.inCp
        out         == ComputePullOutcome(store, visibleIds, inCp, ev.limit, "Full")
        obsIds      == ev.returnedIds
        obsSet      == SeqToSet(obsIds)
        obsNonEmpty == Len(obsIds) > 0
        obsMonoOk   == IF obsNonEmpty THEN CpGt(ev.outCp, inCp) ELSE ev.outCp = inCp
        cpExactOk   == ev.outCp = out.serverOutCp
    IN /\ c \in PullClients
       /\ "Read" \in ClientPerms(c)
       /\ inCp = clientCp[c]
       /\ obsIds = out.pageIds
       /\ clientCp' = [clientCp EXCEPT ![c] = ev.outCp]
       /\ pullState' = [pullState EXCEPT ![c] = IF obsNonEmpty THEN "Pulling" ELSE "CaughtUp"]
       /\ pulledVer' = [pulledVer EXCEPT ![c] =
              [d \in DocIds |->
                  IF d \in obsSet /\ store[d] # NoDoc /\ store[d].ver > pulledVer[c][d]
                  THEN store[d].ver
                  ELSE pulledVer[c][d]]]
       /\ clientLocal' = [clientLocal EXCEPT ![c] =
              [d \in DocIds |->
                  IF d \in obsSet /\ store[d] # NoDoc /\ store[d].ver >= LocalVer(clientLocal[c][d])
                  THEN ClientDoc(store[d])
                  ELSE clientLocal[c][d]]]
       /\ checkpointMonotonicityOk' = (checkpointMonotonicityOk /\ obsMonoOk /\ cpExactOk)
       /\ pc' = pc + 1
       /\ UNCHANGED <<store, clock, pushTx, subInbox, unauthDisclosed,
                      subScopeViolations, openUncommittedTx, rcsiHiddenIds>>

TracePushReadDenied(ev) ==
    LET c == ev.client
    IN /\ c \in Clients
       /\ "Read" \notin ClientPerms(c)
       /\ pushTx[c].stage \in {"Idle", "AuthDenied"}
       /\ pushTx' = [pushTx EXCEPT ![c] = AuthDeniedTxFor(DocIds, <<>>)]
       /\ unauthDisclosed' = unauthDisclosed \cup
              { <<c, d, CurrentVer(store[d])>> : d \in ev.disclosedIds }
       /\ pc' = pc + 1
       /\ UNCHANGED <<store, clock, clientCp, pullState, pulledVer, clientLocal,
                      subInbox, subScopeViolations, checkpointMonotonicityOk,
                      openUncommittedTx, rcsiHiddenIds>>

TracePushCategorize(ev) ==
    LET c         == ev.client
        cat       == CategorizeBatch(store, DocIds, ev.batch)
        createIds == [i \in 1..Len(cat.creates) |-> cat.creates[i].docId]
        updateIds == [i \in 1..Len(cat.updates) |-> cat.updates[i].docId]
    IN /\ c \in Clients
       /\ "Read" \in ClientPerms(c)
       /\ pushTx[c].stage \in {"Idle", "AuthDenied"}
       /\ ev.conflictIds = cat.conflictIds
       /\ ev.createIds = createIds
       /\ ev.updateIds = updateIds
       /\ IF cat.conflictIds # {}
          THEN /\ pushTx' = [pushTx EXCEPT ![c] = IdleTxFor(DocIds)]
               /\ clientLocal' = IF c \in PullClients
                                 THEN [clientLocal EXCEPT ![c] =
                                         [d \in DocIds |->
                                             IF d \in cat.storedConflictIds /\ store[d].ver >= LocalVer(clientLocal[c][d])
                                             THEN ClientDoc(store[d])
                                             ELSE clientLocal[c][d]]]
                                 ELSE clientLocal
          ELSE /\ pushTx' = [pushTx EXCEPT ![c] =
                      [ stage        |-> "Categorized",
                        creates      |-> cat.creates,
                        updates      |-> cat.updates,
                        observedVer  |-> cat.observedVer,
                        stagedWrites |-> <<>>,
                        stampedTs    |-> 0 ]]
               /\ UNCHANGED clientLocal
       /\ pc' = pc + 1
       /\ UNCHANGED <<store, clock, clientCp, pullState, pulledVer, subInbox,
                      unauthDisclosed, subScopeViolations, checkpointMonotonicityOk,
                      openUncommittedTx, rcsiHiddenIds>>

TracePushWriteDenied(ev) ==
    LET c      == ev.client
        tx     == pushTx[c]
        reqOps == RequiredWriteOps(tx.creates, tx.updates)
    IN /\ c \in Clients
       /\ tx.stage = "Categorized"
       /\ ~(reqOps \subseteq ClientPerms(c))
       /\ pushTx' = [pushTx EXCEPT ![c] = AuthDeniedTxFor(DocIds, ev.stagedWrites)]
       /\ pc' = pc + 1
       /\ UNCHANGED <<store, clock, clientCp, pullState, pulledVer, clientLocal,
                      subInbox, unauthDisclosed, subScopeViolations,
                      checkpointMonotonicityOk, openUncommittedTx, rcsiHiddenIds>>

TracePushApply(ev) ==
    LET c         == ev.client
        tx        == pushTx[c]
        reqOps    == RequiredWriteOps(tx.creates, tx.updates)
        allStaged == [i \in 1..Len(tx.creates) |-> tx.creates[i].docId]
                     \o [i \in 1..Len(tx.updates) |-> tx.updates[i].docId]
    IN /\ c \in Clients
       /\ tx.stage = "Categorized"
       /\ reqOps \subseteq ClientPerms(c)
       /\ ev.stagedWrites = allStaged
       /\ pushTx' = [pushTx EXCEPT ![c] =
              [ @ EXCEPT !.stage        = "Applied",
                         !.stagedWrites = allStaged ]]
       /\ pc' = pc + 1
       /\ UNCHANGED <<store, clock, clientCp, pullState, pulledVer, clientLocal,
                      subInbox, unauthDisclosed, subScopeViolations,
                      checkpointMonotonicityOk, openUncommittedTx, rcsiHiddenIds>>

TracePushCommit(ev) ==
    LET c           == ev.client
        tx          == pushTx[c]
        rows        == tx.creates \o tx.updates
        touchedIds  == SeqToSet(tx.stagedWrites)
        occConflict == { d \in touchedIds : CurrentVer(store[d]) # tx.observedVer[d] }
    IN /\ c \in Clients
       /\ tx.stage = "Applied"
       /\ IF ev.outcome = "OccConflict"
          THEN LET existingConflicts == { d \in occConflict : store[d] # NoDoc }
               IN /\ occConflict # {}
                  /\ existingConflicts # {}
                  /\ ev.returnedConflictIds = existingConflicts
                  /\ pushTx' = [pushTx EXCEPT ![c] = IdleTxFor(DocIds)]
                  /\ clientLocal' = IF c \in PullClients
                                    THEN [clientLocal EXCEPT ![c] =
                                            [d \in DocIds |->
                                                IF d \in existingConflicts /\ store[d].ver >= LocalVer(clientLocal[c][d])
                                                THEN ClientDoc(store[d])
                                                ELSE clientLocal[c][d]]]
                                    ELSE clientLocal
                  /\ UNCHANGED <<store, clock, subInbox, rcsiHiddenIds>>
          ELSE /\ ev.outcome = "Committed"
               /\ ev.commitTs >= clock
               /\ ev.commitTs <= MaxClock
               /\ LET newStore ==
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
                                        updatedAt |-> ev.commitTs,
                                        topics    |-> row.topics ]]
                      hasOpenTx == \E d \in DocIds : openUncommittedTx[d] > 0
                  IN /\ store' = newStore
                     /\ clock' = ev.commitTs
                     /\ pushTx' = [pushTx EXCEPT ![c] = IdleTxFor(DocIds)]
                     /\ subInbox' = [s \in Clients |->
                            IF s \in Subscribers /\ "Read" \in ClientPerms(s)
                            THEN EnqueuePerDocEvents(subInbox[s], s, newStore, tx.stagedWrites)
                            ELSE subInbox[s]]
                     /\ rcsiHiddenIds' = IF hasOpenTx THEN rcsiHiddenIds \cup touchedIds ELSE rcsiHiddenIds
                     /\ UNCHANGED clientLocal
       /\ pc' = pc + 1
       /\ UNCHANGED <<clientCp, pullState, pulledVer, unauthDisclosed,
                      subScopeViolations, checkpointMonotonicityOk, openUncommittedTx>>

TraceSubscriptionBroadcast(ev) ==
    /\ subInbox' = [s \in Clients |->
           IF s \in Subscribers /\ "Read" \in ClientPerms(s)
           THEN IF ev.docs = {}
                THEN Append(subInbox[s], {})
                ELSE LET matched == { d \in ev.docs : MatchesSub(s, d.topics) }
                     IN IF matched # {}
                        THEN Append(subInbox[s], matched)
                        ELSE subInbox[s]
           ELSE subInbox[s]]
    /\ pc' = pc + 1
    /\ UNCHANGED <<store, clock, pushTx, clientCp, pullState, pulledVer, clientLocal,
                   unauthDisclosed, subScopeViolations, checkpointMonotonicityOk,
                   openUncommittedTx, rcsiHiddenIds>>

TraceDeliverSubscription(ev) ==
    LET c       == ev.client
        obsDocs == ev.deliveredDocs
        badEvs  == IF ClientSubUnfiltered(c)
                   THEN {}
                   ELSE UNION { IF (d.topics \cap ClientSubTopics(c)) = {}
                                THEN IF d.topics = {}
                                     THEN { <<c, d.id, "">> }
                                     ELSE { <<c, d.id, t>> : t \in d.topics }
                                ELSE {} : d \in obsDocs }
    IN /\ c \in Subscribers
       /\ "Read" \in ClientPerms(c)
       /\ Len(subInbox[c]) > 0
       /\ IF badEvs # {}
          THEN /\ subScopeViolations' = subScopeViolations \cup badEvs
               /\ subInbox' = [subInbox EXCEPT ![c] = Tail(@)]
               /\ UNCHANGED clientLocal
          ELSE LET expectedBatch == Head(subInbox[c])
                   expectedIds   == { e.id : e \in expectedBatch }
                   obsIds        == { d.id : d \in obsDocs }
               IN /\ obsIds = expectedIds
                  /\ subInbox' = [subInbox EXCEPT ![c] = Tail(@)]
                  /\ subScopeViolations' = subScopeViolations
                  /\ clientLocal' = IF c \in PullClients
                                    THEN [clientLocal EXCEPT ![c] =
                                            [d \in DocIds |->
                                                IF \E e \in expectedBatch : e.id = d /\ e.ver >= LocalVer(clientLocal[c][d])
                                                THEN LET e == CHOOSE x \in expectedBatch : x.id = d
                                                     IN [ver |-> e.ver, val |-> e.val, isDeleted |-> e.isDeleted]
                                                ELSE clientLocal[c][d]]]
                                    ELSE clientLocal
       /\ pc' = pc + 1
       /\ UNCHANGED <<store, clock, pushTx, clientCp, pullState, pulledVer,
                      unauthDisclosed, checkpointMonotonicityOk,
                      openUncommittedTx, rcsiHiddenIds>>

TraceUncommittedTxBegin(ev) ==
    LET d == ev.docId
    IN /\ d \in DocIds
       /\ openUncommittedTx[d] = 0
       /\ ev.stampedTs >= clock
       /\ ev.stampedTs <= MaxClock
       /\ openUncommittedTx' = [openUncommittedTx EXCEPT ![d] = ev.stampedTs]
       /\ clock' = ev.stampedTs
       /\ pc' = pc + 1
       /\ UNCHANGED <<store, pushTx, clientCp, pullState, pulledVer, clientLocal,
                      subInbox, unauthDisclosed, subScopeViolations,
                      checkpointMonotonicityOk, rcsiHiddenIds>>

TraceUncommittedTxCommit(ev) ==
    LET d           == ev.docId
        stampedTs   == openUncommittedTx[d]
        pVer        == CurrentVer(store[d])
        nextOpen    == [openUncommittedTx EXCEPT ![d] = 0]
        stillHasTx  == \E x \in DocIds : nextOpen[x] > 0
    IN /\ d \in DocIds
       /\ stampedTs > 0
       /\ store' = [store EXCEPT ![d] =
              [ ver       |-> pVer + 1,
                baseVer   |-> pVer,
                prevVer   |-> pVer,
                val       |-> ev.newVal,
                isDeleted |-> ev.del,
                updatedAt |-> stampedTs,
                topics    |-> ev.topics ]]
       /\ openUncommittedTx' = nextOpen
       /\ rcsiHiddenIds' = IF stillHasTx THEN rcsiHiddenIds ELSE {}
       /\ pc' = pc + 1
       /\ UNCHANGED <<clock, pushTx, clientCp, pullState, pulledVer, clientLocal,
                      subInbox, unauthDisclosed, subScopeViolations,
                      checkpointMonotonicityOk>>

TraceStep ==
    /\ pc <= Len(Trace)
    /\ LET ev == Trace[pc]
       IN CASE ev.action = "Pull"                  -> TracePull(ev)
            [] ev.action = "PushReadDenied"        -> TracePushReadDenied(ev)
            [] ev.action = "PushCategorize"        -> TracePushCategorize(ev)
            [] ev.action = "PushWriteDenied"       -> TracePushWriteDenied(ev)
            [] ev.action = "PushApply"             -> TracePushApply(ev)
            [] ev.action = "PushCommit"            -> TracePushCommit(ev)
            [] ev.action = "SubscriptionBroadcast" -> TraceSubscriptionBroadcast(ev)
            [] ev.action = "DeliverSubscription"   -> TraceDeliverSubscription(ev)
            [] ev.action = "UncommittedTxBegin"    -> TraceUncommittedTxBegin(ev)
            [] ev.action = "UncommittedTxCommit"   -> TraceUncommittedTxCommit(ev)

TraceComplete ==
    /\ pc = Len(Trace) + 1
    /\ UNCHANGED traceVars

TraceNext ==
    \/ TraceStep
    \/ TraceComplete

TraceSpec ==
    TraceInit /\ [][TraceNext]_traceVars /\ WF_traceVars(TraceNext)

-----------------------------------------------------------------------------
(* Safety invariants & trace completion property                           *)
-----------------------------------------------------------------------------

NoUnauthorizedDisclosure ==
    NoUnauthorizedDisclosureHold(
        { c \in Clients : "Read" \notin ClientPerms(c) },
        subInbox,
        unauthDisclosed,
        subScopeViolations)

NoPartialBatchWrite ==
    NoPartialBatchWriteHold(Clients, pushTx)

NoLostCommittedUpdate ==
    NoLostCommittedUpdateHold(DocIds, store)

CheckpointMonotonicity ==
    checkpointMonotonicityOk

NoSkippedDocumentAcrossTies ==
    NoSkippedDocumentAcrossTiesHold(PullClients, DocIds, store, clientCp, pulledVer)

TraceReachedEnd ==
    <>(pc = Len(Trace) + 1)

=============================================================================
