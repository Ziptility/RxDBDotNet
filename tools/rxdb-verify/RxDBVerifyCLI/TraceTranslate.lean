module

public import RxDBVerifyCore.Iso8601
public import RxDBVerifyCore.TlaIdent
public import RxDBVerifyCore.Compress
public import RxDBVerifyCore.AssumedVersion
public import RxDBVerifyCLI.Json

public section

namespace RxDBVerifyCLI.TraceTranslate

open RxDBVerifyCLI

def schemaVersionExpected : Int := 1

def maxTraceEvents : Nat := 5000

def validPerms : List String := ["Read", "Create", "Update", "Delete"]

def hasControlChars (s : String) : Bool :=
  s.toList.any fun c => c.toNat < 0x20 || c.toNat == 0x7F

def isAsciiSpaceChar (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\n' || c == '\r' || c.toNat == 11 || c.toNat == 12

def isAllAsciiSpace (s : String) : Bool :=
  s.toList.all isAsciiSpaceChar

def splitLinesGo (cur : List Char) (acc : List String) : List Char → List String
  | [] =>
    let last := String.ofList cur.reverse
    (last :: acc).reverse
  | '\r' :: '\n' :: rest =>
    splitLinesGo [] (String.ofList cur.reverse :: acc) rest
  | '\n' :: rest =>
    splitLinesGo [] (String.ofList cur.reverse :: acc) rest
  | '\r' :: rest =>
    splitLinesGo [] (String.ofList cur.reverse :: acc) rest
  | c :: rest =>
    splitLinesGo (c :: cur) acc rest

def nonBlankLines (text : String) : List String :=
  (splitLinesGo [] [] text.toList).filter fun line => !isAllAsciiSpace line

def requireField (fields : List (String × Json.Value)) (key label : String) :
    Except String Json.Value :=
  match Json.lookupField fields key with
  | some v => .ok v
  | none => .error s!"Missing required field '{label}'"

def requireObj (v : Json.Value) (label : String) : Except String (List (String × Json.Value)) :=
  match v with
  | .obj kvs => .ok kvs
  | _ => .error s!"Field '{label}' must be a JSON object"

def requireArr (v : Json.Value) (label : String) : Except String (List Json.Value) :=
  match v with
  | .arr xs => .ok xs
  | _ => .error s!"Field '{label}' must be a JSON array"

def requireBool (v : Json.Value) (label : String) : Except String Bool :=
  match v with
  | .bool b => .ok b
  | _ => .error s!"Field '{label}' must be a boolean"

def requireNonEmptyStr (v : Json.Value) (label : String) : Except String String :=
  match v with
  | .str s =>
    if isAllAsciiSpace s || hasControlChars s then
      .error s!"Field '{label}' must be a non-empty string without ASCII control characters"
    else
      .ok s
  | _ => .error s!"Field '{label}' must be a non-empty string without ASCII control characters"

def requireTlaIdent (v : Json.Value) (label : String) (allowEmpty : Bool := false) :
    Except String String :=
  match v with
  | .str s =>
    if RxDBVerifyCore.TlaIdent.isValidTlaIdent allowEmpty s then
      .ok s
    else
      .error s!"Field '{label}' is not a valid TLA+ identifier string: {s.quote}"
  | _ => .error s!"Field '{label}' must be a string"

def requireIsoTicks (v : Json.Value) (label : String) : Except String Nat := do
  let text ← requireNonEmptyStr v label
  match RxDBVerifyCore.Iso8601.parseIso8601UtcTicks text with
  | some ticks => .ok ticks
  | none => .error s!"Invalid ISO-8601 timestamp for '{label}': {text.quote}"

def requireNatMin (v : Json.Value) (label : String) (minVal : Int) : Except String Nat :=
  match v with
  | .int n =>
    if n ≥ minVal then
      .ok n.toNat
    else
      .error s!"Field '{label}' must be an integer >= {minVal}"
  | _ => .error s!"Field '{label}' must be an integer >= {minVal}"

def optBool (fields : List (String × Json.Value)) (key label : String) (dflt : Bool) :
    Except String Bool :=
  match Json.lookupField fields key with
  | none => .ok dflt
  | some v => requireBool v label

def dedupStrAcc (acc : List String) : List String → List String
  | [] => acc.reverse
  | x :: xs =>
    if acc.contains x then dedupStrAcc acc xs else dedupStrAcc (x :: acc) xs

def parseTopicsValue (v : Json.Value) (label : String) : Except String (List String) :=
  match v with
  | .null => .ok []
  | .arr items =>
    let rec go (idx : Nat) (acc : List String) : List Json.Value → Except String (List String)
      | [] => .ok acc.reverse
      | x :: xs => do
        let t ← requireTlaIdent x s!"{label}[{idx}]" false
        let acc' := if acc.contains t then acc else t :: acc
        go (idx + 1) acc' xs
    go 0 [] items
  | _ => .error s!"Field '{label}' must be a JSON array"

def optTopics (fields : List (String × Json.Value)) (key label : String) :
    Except String (List String) :=
  match Json.lookupField fields key with
  | none => .ok []
  | some v => parseTopicsValue v label

def parseStringArray (v : Json.Value) (label : String) : Except String (List String) := do
  let items ← requireArr v label
  let rec go (acc : List String) : List Json.Value → Except String (List String)
    | [] => .ok acc.reverse
    | x :: xs => do
      let s ← requireNonEmptyStr x s!"{label}[]"
      go (s :: acc) xs
  go [] items

structure ClientCfg where
  name : String
  perms : List String
  pull : Bool
  subscriber : Bool
  subTopics : List String
  subUnfiltered : Bool

structure InitDoc where
  docId : String
  updatedAtTicks : Nat
  isDeleted : Bool
  topics : List String
  value : String

structure CpSpec where
  lastDocumentId : String
  updatedAtTicks : Nat

structure AssumedSpec where
  value : String
  updatedAtTicks : Nat
  isDeleted : Bool

structure BatchRow where
  docId : String
  newVal : String
  isDeleted : Bool
  topics : List String
  assumed : Option AssumedSpec

structure BroadcastDoc where
  docId : String
  value : String
  isDeleted : Bool
  topics : List String

structure DeliveredDoc where
  docId : String
  topics : List String

inductive PushCommitOutcome where
  | committed (commitTicks : Nat)
  | occConflict (returnedConflictIds : List String)

inductive ParsedEvent where
  | pull (client : String) (limit : Nat) (inCp outCp : Option CpSpec) (returnedIds : List String)
  | pushReadDenied (client : String) (disclosedIds : List String)
  | pushCategorize (client : String) (batch : List BatchRow) (conflictIds createIds updateIds : List String)
  | pushApply (client : String) (stagedWrites : List String)
  | pushWriteDenied (client : String) (stagedWrites : List String)
  | pushCommit (client : String) (outcome : PushCommitOutcome)
  | subscriptionBroadcast (docs : List BroadcastDoc)
  | deliverSubscription (client : String) (deliveredDocs : List DeliveredDoc)
  | uncommittedTxBegin (docId : String) (stampedTicks : Nat)
  | uncommittedTxCommit (docId newVal : String) (isDeleted : Bool) (topics : List String)

structure ParsedTrace where
  scenario : String
  clients : List ClientCfg
  initialDocuments : List InitDoc
  initialCheckpoints : List (String × Option CpSpec)
  events : List ParsedEvent

def findClient? (clients : List ClientCfg) (name : String) : Option ClientCfg :=
  clients.find? fun c => c.name == name

def parsePerms (v : Json.Value) (clientName : String) : Except String (List String) := do
  let items ← requireArr v s!"header.clients.{clientName}.perms"
  let rec go (idx : Nat) (acc : List String) : List Json.Value → Except String (List String)
    | [] => .ok acc.reverse
    | x :: xs => do
      let p ← requireNonEmptyStr x s!"header.clients.{clientName}.perms[{idx}]"
      if !validPerms.contains p then
        .error s!"Unsupported permission {p.quote} for client {clientName.quote}"
      else
        let acc' := if acc.contains p then acc else p :: acc
        go (idx + 1) acc' xs
  go 0 [] items

def parseClients (fields : List (String × Json.Value)) : Except String (List ClientCfg) := do
  if fields.isEmpty then
    .error "header.clients must declare at least one client"
  else
    let rec go (acc : List ClientCfg) :
        List (String × Json.Value) → Except String (List ClientCfg)
      | [] => .ok acc.reverse
      | (rawName, rawCfg) :: rest => do
        let name ← requireTlaIdent (.str rawName) "header.clients.<key>" false
        let cfg ← requireObj rawCfg s!"header.clients.{name}"
        let rawPerms ← requireField cfg "perms" s!"header.clients.{name}.perms"
        let perms ← parsePerms rawPerms name
        let pull ← optBool cfg "pull" s!"header.clients.{name}.pull" false
        let subscriber ← optBool cfg "subscriber" s!"header.clients.{name}.subscriber" false
        let subTopics ← optTopics cfg "subTopics" s!"header.clients.{name}.subTopics"
        let subUnfiltered ← optBool cfg "subUnfiltered" s!"header.clients.{name}.subUnfiltered" false
        go ({ name, perms, pull, subscriber, subTopics, subUnfiltered } :: acc) rest
    go [] fields

def parseInitialDocs (items : List Json.Value) : Except String (List InitDoc) :=
  let rec go (idx : Nat) (seen : List String) (acc : List InitDoc) :
      List Json.Value → Except String (List InitDoc)
    | [] => .ok acc.reverse
    | item :: rest => do
      let doc ← requireObj item s!"header.initialDocuments[{idx}]"
      let rawId ← requireField doc "id" s!"header.initialDocuments[{idx}].id"
      let docId ← requireNonEmptyStr rawId s!"header.initialDocuments[{idx}].id"
      if seen.contains docId then
        .error s!"Duplicate initial document id: {docId.quote}"
      else
        let rawUpd ← requireField doc "updatedAt" s!"header.initialDocuments[{idx}].updatedAt"
        let updatedAtTicks ← requireIsoTicks rawUpd s!"header.initialDocuments[{idx}].updatedAt"
        let isDeleted ← optBool doc "isDeleted" s!"header.initialDocuments[{idx}].isDeleted" false
        let topics ← optTopics doc "topics" s!"header.initialDocuments[{idx}].topics"
        let rawVal ← requireField doc "value" s!"header.initialDocuments[{idx}].value"
        let value ← requireNonEmptyStr rawVal s!"header.initialDocuments[{idx}].value"
        go (idx + 1) (docId :: seen) ({ docId, updatedAtTicks, isDeleted, topics, value } :: acc) rest
  go 0 [] [] items

def parseInitCheckpoints (clients : List ClientCfg) (fields : List (String × Json.Value)) :
    Except String (List (String × Option CpSpec)) :=
  let rec go (acc : List (String × Option CpSpec)) :
      List (String × Json.Value) → Except String (List (String × Option CpSpec))
    | [] => .ok acc.reverse
    | (rawClient, rawCp) :: rest => do
      let clientName ← requireTlaIdent (.str rawClient) "header.initialCheckpoints.<key>" false
      match findClient? clients clientName with
      | some cfg =>
        if !cfg.pull then
          .error s!"initialCheckpoints client {clientName.quote} must be declared with pull=true"
        else
          match rawCp with
          | .null => go ((clientName, none) :: acc) rest
          | _ =>
            let cp ← requireObj rawCp s!"header.initialCheckpoints.{clientName}"
            let rawLastId ← requireField cp "lastDocumentId" s!"header.initialCheckpoints.{clientName}.lastDocumentId"
            let lastDocumentId ← requireNonEmptyStr rawLastId s!"header.initialCheckpoints.{clientName}.lastDocumentId"
            let rawUpd ← requireField cp "updatedAt" s!"header.initialCheckpoints.{clientName}.updatedAt"
            let updatedAtTicks ← requireIsoTicks rawUpd s!"header.initialCheckpoints.{clientName}.updatedAt"
            go ((clientName, some { lastDocumentId, updatedAtTicks }) :: acc) rest
      | none =>
        .error s!"initialCheckpoints client {clientName.quote} must be declared with pull=true"
  go [] fields

def parseEventCp (v : Json.Value) (label : String) : Except String (Option CpSpec) :=
  match v with
  | .null => .ok none
  | _ => do
    let cp ← requireObj v label
    let lastIdV ← requireField cp "lastDocumentId" s!"{label}.lastDocumentId"
    let updV ← requireField cp "updatedAt" s!"{label}.updatedAt"
    match lastIdV, updV with
    | .null, .null => .ok none
    | _, _ =>
      let lastDocumentId ← requireNonEmptyStr lastIdV s!"{label}.lastDocumentId"
      let updatedAtTicks ← requireIsoTicks updV s!"{label}.updatedAt"
      .ok (some { lastDocumentId, updatedAtTicks })

def requireKnownClient (clients : List ClientCfg) (fields : List (String × Json.Value))
    (label : String) : Except String String := do
  let raw ← requireField fields "client" label
  let c ← requireTlaIdent raw label false
  match findClient? clients c with
  | some _ => .ok c
  | none => .error s!"Undeclared client {c.quote} in {label}"

def parseBatchRows (items : List Json.Value) (evIdx : Nat) : Except String (List BatchRow) := do
  if items.isEmpty then
    .error s!"event[{evIdx}].batch must not be empty"
  else
    let rec go (rIdx : Nat) (acc : List BatchRow) : List Json.Value → Except String (List BatchRow)
      | [] => .ok acc.reverse
      | rowV :: rest => do
        let row ← requireObj rowV s!"event[{evIdx}].batch[{rIdx}]"
        let docIdV ← requireField row "docId" s!"event[{evIdx}].batch[{rIdx}].docId"
        let docId ← requireNonEmptyStr docIdV s!"event[{evIdx}].batch[{rIdx}].docId"
        let newValV ← requireField row "newVal" s!"event[{evIdx}].batch[{rIdx}].newVal"
        let newVal ← requireNonEmptyStr newValV s!"event[{evIdx}].batch[{rIdx}].newVal"
        let isDeleted ← optBool row "del" s!"event[{evIdx}].batch[{rIdx}].del" false
        let topics ← optTopics row "topics" s!"event[{evIdx}].batch[{rIdx}].topics"
        let assumedV ← requireField row "assumed" s!"event[{evIdx}].batch[{rIdx}].assumed"
        let assumed ← match assumedV with
          | .null => .ok none
          | _ =>
            let aObj ← requireObj assumedV s!"event[{evIdx}].batch[{rIdx}].assumed"
            let aValV ← requireField aObj "value" s!"event[{evIdx}].batch[{rIdx}].assumed.value"
            let aVal ← requireNonEmptyStr aValV s!"event[{evIdx}].batch[{rIdx}].assumed.value"
            let aUpdV ← requireField aObj "updatedAt" s!"event[{evIdx}].batch[{rIdx}].assumed.updatedAt"
            let aTicks ← requireIsoTicks aUpdV s!"event[{evIdx}].batch[{rIdx}].assumed.updatedAt"
            let aDel ← optBool aObj "isDeleted" s!"event[{evIdx}].batch[{rIdx}].assumed.isDeleted" false
            .ok (some { value := aVal, updatedAtTicks := aTicks, isDeleted := aDel })
        go (rIdx + 1) ({ docId, newVal, isDeleted, topics, assumed } :: acc) rest
    go 0 [] items

def parseBroadcastDocs (items : List Json.Value) (evIdx : Nat) :
    Except String (List BroadcastDoc) :=
  let rec go (dIdx : Nat) (acc : List BroadcastDoc) :
      List Json.Value → Except String (List BroadcastDoc)
    | [] => .ok acc.reverse
    | docV :: rest => do
      let doc ← requireObj docV s!"event[{evIdx}].docs[{dIdx}]"
      let idV ← requireField doc "id" s!"event[{evIdx}].docs[{dIdx}].id"
      let docId ← requireNonEmptyStr idV s!"event[{evIdx}].docs[{dIdx}].id"
      let valV ← requireField doc "value" s!"event[{evIdx}].docs[{dIdx}].value"
      let value ← requireNonEmptyStr valV s!"event[{evIdx}].docs[{dIdx}].value"
      let isDeleted ← optBool doc "isDeleted" s!"event[{evIdx}].docs[{dIdx}].isDeleted" false
      let topics ← optTopics doc "topics" s!"event[{evIdx}].docs[{dIdx}].topics"
      go (dIdx + 1) ({ docId, value, isDeleted, topics } :: acc) rest
  go 0 [] items

def parseDeliveredDocs (items : List Json.Value) (evIdx : Nat) :
    Except String (List DeliveredDoc) :=
  let rec go (dIdx : Nat) (acc : List DeliveredDoc) :
      List Json.Value → Except String (List DeliveredDoc)
    | [] => .ok acc.reverse
    | docV :: rest => do
      let doc ← requireObj docV s!"event[{evIdx}].deliveredDocs[{dIdx}]"
      let idV ← requireField doc "id" s!"event[{evIdx}].deliveredDocs[{dIdx}].id"
      let docId ← requireNonEmptyStr idV s!"event[{evIdx}].deliveredDocs[{dIdx}].id"
      let topics ← optTopics doc "topics" s!"event[{evIdx}].deliveredDocs[{dIdx}].topics"
      go (dIdx + 1) ({ docId, topics } :: acc) rest
  go 0 [] items

def parseOneEvent (clients : List ClientCfg) (lineNo evIdx : Nat) (rawLine : String) :
    Except String ParsedEvent := do
  let evVal ← match Json.parse rawLine with
    | .ok v => .ok v
    | .error e => .error s!"Malformed JSON in trace event line {lineNo}: {e}"
  let ev ← requireObj evVal s!"event(line {lineNo})"
  match Json.lookupField ev "kind" with
  | some (.str "event") => pure ()
  | _ => .error s!"Line {lineNo} must have kind='event'"
  let actionV ← requireField ev "action" s!"event(line {lineNo}).action"
  let action ← requireNonEmptyStr actionV s!"event(line {lineNo}).action"
  match action with
  | "Pull" =>
    let client ← requireKnownClient clients ev s!"event[{evIdx}].client"
    let limitV ← requireField ev "limit" s!"event[{evIdx}].limit"
    let limit ← requireNatMin limitV s!"event[{evIdx}].limit" 1
    let inCpV ← requireField ev "inCp" s!"event[{evIdx}].inCp"
    let inCp ← parseEventCp inCpV s!"event[{evIdx}].inCp"
    let outCpV ← requireField ev "outCp" s!"event[{evIdx}].outCp"
    let outCp ← parseEventCp outCpV s!"event[{evIdx}].outCp"
    let retV ← requireField ev "returnedIds" s!"event[{evIdx}].returnedIds"
    let returnedIds ← parseStringArray retV s!"event[{evIdx}].returnedIds"
    .ok (.pull client limit inCp outCp returnedIds)
  | "PushReadDenied" =>
    let client ← requireKnownClient clients ev s!"event[{evIdx}].client"
    let discV ← requireField ev "disclosedIds" s!"event[{evIdx}].disclosedIds"
    let disclosedIds ← parseStringArray discV s!"event[{evIdx}].disclosedIds"
    .ok (.pushReadDenied client disclosedIds)
  | "PushCategorize" =>
    let client ← requireKnownClient clients ev s!"event[{evIdx}].client"
    let batchV ← requireField ev "batch" s!"event[{evIdx}].batch"
    let batchArr ← requireArr batchV s!"event[{evIdx}].batch"
    let batch ← parseBatchRows batchArr evIdx
    let confV ← requireField ev "conflictIds" s!"event[{evIdx}].conflictIds"
    let conflictIds ← parseStringArray confV s!"event[{evIdx}].conflictIds"
    let createV ← requireField ev "createIds" s!"event[{evIdx}].createIds"
    let createIds ← parseStringArray createV s!"event[{evIdx}].createIds"
    let updateV ← requireField ev "updateIds" s!"event[{evIdx}].updateIds"
    let updateIds ← parseStringArray updateV s!"event[{evIdx}].updateIds"
    .ok (.pushCategorize client batch conflictIds createIds updateIds)
  | "PushApply" =>
    let client ← requireKnownClient clients ev s!"event[{evIdx}].client"
    let stagedV ← requireField ev "stagedWrites" s!"event[{evIdx}].stagedWrites"
    let stagedWrites ← parseStringArray stagedV s!"event[{evIdx}].stagedWrites"
    if stagedWrites.isEmpty then
      .error s!"event[{evIdx}].stagedWrites must not be empty"
    else
      .ok (.pushApply client stagedWrites)
  | "PushWriteDenied" =>
    let client ← requireKnownClient clients ev s!"event[{evIdx}].client"
    let stagedV ← requireField ev "stagedWrites" s!"event[{evIdx}].stagedWrites"
    let stagedWrites ← parseStringArray stagedV s!"event[{evIdx}].stagedWrites"
    .ok (.pushWriteDenied client stagedWrites)
  | "PushCommit" =>
    let client ← requireKnownClient clients ev s!"event[{evIdx}].client"
    let outcomeV ← requireField ev "outcome" s!"event[{evIdx}].outcome"
    let outcome ← requireNonEmptyStr outcomeV s!"event[{evIdx}].outcome"
    if outcome == "Committed" then
      let tsV ← requireField ev "commitTs" s!"event[{evIdx}].commitTs"
      let commitTicks ← requireIsoTicks tsV s!"event[{evIdx}].commitTs"
      .ok (.pushCommit client (.committed commitTicks))
    else if outcome == "OccConflict" then
      let retV ← requireField ev "returnedConflictIds" s!"event[{evIdx}].returnedConflictIds"
      let retIds ← parseStringArray retV s!"event[{evIdx}].returnedConflictIds"
      .ok (.pushCommit client (.occConflict retIds))
    else
      .error s!"Unsupported PushCommit outcome {outcome.quote} in event[{evIdx}]"
  | "SubscriptionBroadcast" =>
    let docsV ← requireField ev "docs" s!"event[{evIdx}].docs"
    let docsArr ← requireArr docsV s!"event[{evIdx}].docs"
    let docs ← parseBroadcastDocs docsArr evIdx
    .ok (.subscriptionBroadcast docs)
  | "DeliverSubscription" =>
    let client ← requireKnownClient clients ev s!"event[{evIdx}].client"
    let docsV ← requireField ev "deliveredDocs" s!"event[{evIdx}].deliveredDocs"
    let docsArr ← requireArr docsV s!"event[{evIdx}].deliveredDocs"
    let docs ← parseDeliveredDocs docsArr evIdx
    .ok (.deliverSubscription client docs)
  | "UncommittedTxBegin" =>
    let docIdV ← requireField ev "docId" s!"event[{evIdx}].docId"
    let docId ← requireNonEmptyStr docIdV s!"event[{evIdx}].docId"
    let tsV ← requireField ev "stampedTs" s!"event[{evIdx}].stampedTs"
    let stampedTicks ← requireIsoTicks tsV s!"event[{evIdx}].stampedTs"
    .ok (.uncommittedTxBegin docId stampedTicks)
  | "UncommittedTxCommit" =>
    let docIdV ← requireField ev "docId" s!"event[{evIdx}].docId"
    let docId ← requireNonEmptyStr docIdV s!"event[{evIdx}].docId"
    let newValV ← requireField ev "newVal" s!"event[{evIdx}].newVal"
    let newVal ← requireNonEmptyStr newValV s!"event[{evIdx}].newVal"
    let isDeleted ← optBool ev "del" s!"event[{evIdx}].del" false
    let topics ← optTopics ev "topics" s!"event[{evIdx}].topics"
    .ok (.uncommittedTxCommit docId newVal isDeleted topics)
  | _ => .error s!"Unsupported event action {action.quote} at line {lineNo}"

def parseTrace (rawBytes : ByteArray) (traceLabel : String) : Except String ParsedTrace := do
  let text ← match String.fromUTF8? rawBytes with
    | some s => .ok s
    | none => .error s!"Trace file is not valid UTF-8: {traceLabel}"
  let lines := nonBlankLines text
  match lines with
  | [] | [_] =>
    .error s!"Trace file must contain a header line and at least one event line: {traceLabel}"
  | headerLine :: eventLines =>
    if eventLines.length > maxTraceEvents then
      .error s!"Trace file exceeds maximum {maxTraceEvents} events: {traceLabel}"
    else
      let headerVal ← match Json.parse headerLine with
        | .ok v => .ok v
        | .error e => .error s!"Malformed JSON in trace header line 1: {e}"
      let header ← requireObj headerVal "header"
      match Json.lookupField header "kind" with
      | some (.str "header") => pure ()
      | _ => .error "Line 1 of trace file must have kind='header'"
      match Json.lookupField header "schemaVersion" with
      | some (.int n) =>
        if n != schemaVersionExpected then
          .error s!"Unsupported trace schemaVersion {n}; expected {schemaVersionExpected}"
        else
          pure ()
      | _ => .error s!"Unsupported trace schemaVersion; expected {schemaVersionExpected}"
      let scenV ← requireField header "scenario" "header.scenario"
      let scenario ← requireTlaIdent scenV "header.scenario" false
      let clientsV ← requireField header "clients" "header.clients"
      let clientsObj ← requireObj clientsV "header.clients"
      let clients ← parseClients clientsObj
      let initialDocuments ← match Json.lookupField header "initialDocuments" with
        | none => .ok []
        | some v =>
          let arr ← requireArr v "header.initialDocuments"
          parseInitialDocs arr
      let initialCheckpoints ← match Json.lookupField header "initialCheckpoints" with
        | none => .ok []
        | some v =>
          let obj ← requireObj v "header.initialCheckpoints"
          parseInitCheckpoints clients obj
      let rec parseEvs (lineNo evIdx : Nat) (acc : List ParsedEvent) :
          List String → Except String (List ParsedEvent)
        | [] => .ok acc.reverse
        | ln :: rest => do
          let ev ← parseOneEvent clients lineNo evIdx ln
          parseEvs (lineNo + 1) (evIdx + 1) (ev :: acc) rest
      let events ← parseEvs 2 1 [] eventLines
      .ok { scenario, clients, initialDocuments, initialCheckpoints, events }

structure DomainAcc where
  docIds : List String
  ticks : List Nat
  values : List String
  topics : List String

def addCpDomains (cp? : Option CpSpec) (acc : DomainAcc) : DomainAcc :=
  match cp? with
  | none => acc
  | some cp =>
    { acc with
      docIds := cp.lastDocumentId :: acc.docIds
      ticks := cp.updatedAtTicks :: acc.ticks }

def addEventDomains (ev : ParsedEvent) (acc : DomainAcc) : DomainAcc :=
  match ev with
  | .pull _ _ inCp outCp retIds =>
    let acc := addCpDomains inCp acc
    let acc := addCpDomains outCp acc
    { acc with docIds := retIds ++ acc.docIds }
  | .pushReadDenied _ discIds =>
    { acc with docIds := discIds ++ acc.docIds }
  | .pushCategorize _ batch confIds createIds updateIds =>
    let acc := batch.foldl (fun a row =>
      let a1 :=
        { a with
          docIds := row.docId :: a.docIds
          values := row.newVal :: a.values
          topics := row.topics ++ a.topics }
      match row.assumed with
      | none => a1
      | some asm =>
        { a1 with
          values := asm.value :: a1.values
          ticks := asm.updatedAtTicks :: a1.ticks }) acc
    { acc with docIds := confIds ++ createIds ++ updateIds ++ acc.docIds }
  | .pushApply _ staged =>
    { acc with docIds := staged ++ acc.docIds }
  | .pushWriteDenied _ staged =>
    { acc with docIds := staged ++ acc.docIds }
  | .pushCommit _ (.committed commitTicks) =>
    { acc with ticks := commitTicks :: acc.ticks }
  | .pushCommit _ (.occConflict retIds) =>
    { acc with docIds := retIds ++ acc.docIds }
  | .subscriptionBroadcast docs =>
    docs.foldl (fun a d =>
      { a with
        docIds := d.docId :: a.docIds
        values := d.value :: a.values
        topics := d.topics ++ a.topics }) acc
  | .deliverSubscription _ docs =>
    docs.foldl (fun a d =>
      { a with
        docIds := d.docId :: a.docIds
        topics := d.topics ++ a.topics }) acc
  | .uncommittedTxBegin docId stampedTicks =>
    { acc with docIds := docId :: acc.docIds, ticks := stampedTicks :: acc.ticks }
  | .uncommittedTxCommit docId newVal _ topics =>
    { acc with
      docIds := docId :: acc.docIds
      values := newVal :: acc.values
      topics := topics ++ acc.topics }

def collectDomains (tr : ParsedTrace) : DomainAcc :=
  let acc0 : DomainAcc := { docIds := [], ticks := [], values := [], topics := [] }
  let acc1 := tr.clients.foldl (fun a c => { a with topics := c.subTopics ++ a.topics }) acc0
  let acc2 := tr.initialDocuments.foldl (fun a d =>
    { a with
      docIds := d.docId :: a.docIds
      ticks := d.updatedAtTicks :: a.ticks
      values := d.value :: a.values
      topics := d.topics ++ a.topics }) acc1
  let acc3 := tr.initialCheckpoints.foldl (fun a pair => addCpDomains pair.2 a) acc2
  tr.events.foldl (fun a ev => addEventDomains ev a) acc3

def bsearchStrGo (arr : Array (String × Nat)) (key : String) (lo hi : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if lo ≥ hi then none
    else
      let mid := (lo + hi) / 2
      if h : mid < arr.size then
        let entry := arr[mid]
        if key == entry.1 then some entry.2
        else if key < entry.1 then bsearchStrGo arr key lo mid fuel
        else bsearchStrGo arr key (mid + 1) hi fuel
      else
        none

def lookupStrId (arr : Array (String × Nat)) (key : String) : Nat :=
  (bsearchStrGo arr key 0 arr.size (arr.size + 1)).getD 0

def bsearchNatGo (arr : Array (Nat × Nat)) (key : Nat) (lo hi : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if lo ≥ hi then none
    else
      let mid := (lo + hi) / 2
      if h : mid < arr.size then
        let entry := arr[mid]
        if key == entry.1 then some entry.2
        else if key < entry.1 then bsearchNatGo arr key lo mid fuel
        else bsearchNatGo arr key (mid + 1) hi fuel
      else
        none

def lookupNatId (arr : Array (Nat × Nat)) (key : Nat) : Nat :=
  (bsearchNatGo arr key 0 arr.size (arr.size + 1)).getD 0

def tlaStr (s : String) : String := "\"" ++ s ++ "\""

def tlaBool (b : Bool) : String := if b then "TRUE" else "FALSE"

def tlaSet (xs : List String) : String := "{" ++ ", ".intercalate xs ++ "}"

def tlaSeq (xs : List String) : String := "<<" ++ ", ".intercalate xs ++ ">>"

def sortStrs (xs : List String) : List String :=
  (RxDBVerifyCore.Compress.compressOrdinals xs).map Prod.fst

def formatCp (docMap : Array (String × Nat)) (tsMap : Array (Nat × Nat)) (cp? : Option CpSpec) :
    String :=
  match cp? with
  | none => "ZeroCp"
  | some cp =>
    let d := lookupStrId docMap cp.lastDocumentId
    let ts := lookupNatId tsMap cp.updatedAtTicks
    s!"[updatedAt |-> {ts}, id |-> {d}]"

def getArrNat (a : Array Nat) (idx : Nat) : Nat :=
  if h : idx < a.size then a[idx] else 0

def getArrHist (a : Array (List RxDBVerifyCore.HistoryEntry)) (idx : Nat) :
    List RxDBVerifyCore.HistoryEntry :=
  if h : idx < a.size then a[idx] else []

def getArrOptNat (a : Array (Option Nat)) (idx : Nat) : Option Nat :=
  if h : idx < a.size then a[idx] else none

def getArrOptStr (a : Array (Option String)) (idx : Nat) : Option String :=
  if h : idx < a.size then a[idx] else none

def setStaged (m : List (String × List (Nat × Nat × Bool))) (client : String)
    (rows : List (Nat × Nat × Bool)) : List (String × List (Nat × Nat × Bool)) :=
  (client, rows) :: m.filter fun kv => kv.1 != client

def popStaged (m : List (String × List (Nat × Nat × Bool))) (client : String) :
    List (Nat × Nat × Bool) × List (String × List (Nat × Nat × Bool)) :=
  let found := (m.find? fun kv => kv.1 == client).map Prod.snd |>.getD []
  (found, m.filter fun kv => kv.1 != client)

structure ReplayState where
  docCurrentVer : Array Nat
  docHistory : Array (List RxDBVerifyCore.HistoryEntry)
  stagedByClient : List (String × List (Nat × Nat × Bool))
  openUncommitted : Array (Option Nat)
  revEvents : List String

def countVersionEvents : List ParsedEvent → Nat
  | [] => 0
  | ev :: rest =>
    let bump := match ev with
      | .pushCommit _ _ => 1
      | .uncommittedTxCommit _ _ _ _ => 1
      | .subscriptionBroadcast _ => 1
      | _ => 0
    bump + countVersionEvents rest

def stepEvent (docMap : Array (String × Nat)) (tsMap : Array (Nat × Nat))
    (valMap : Array (String × Nat)) (mismatchVer : Nat)
    (st : ReplayState) (ev : ParsedEvent) : ReplayState :=
  match ev with
  | .pull client limit inCp outCp retIds =>
    let inStr := formatCp docMap tsMap inCp
    let outStr := formatCp docMap tsMap outCp
    let retStrs := retIds.map fun raw => toString (lookupStrId docMap raw)
    let line :=
      s!"[action |-> \"Pull\", client |-> {tlaStr client}, limit |-> {limit}, inCp |-> {inStr}, outCp |-> {outStr}, returnedIds |-> {tlaSeq retStrs}]"
    { st with revEvents := line :: st.revEvents }
  | .pushReadDenied client discIds =>
    let discStrs := discIds.map fun raw => toString (lookupStrId docMap raw)
    let line :=
      s!"[action |-> \"PushReadDenied\", client |-> {tlaStr client}, disclosedIds |-> {tlaSet discStrs}]"
    { st with revEvents := line :: st.revEvents }
  | .pushCategorize client batch confIds createIds updateIds =>
    let rowOut := batch.map fun row =>
      let d := lookupStrId docMap row.docId
      let newVal := lookupStrId valMap row.newVal
      let topics := sortStrs row.topics
      let assumedStr := match row.assumed with
        | none => "NoDoc"
        | some asm =>
          let aVal := lookupStrId valMap asm.value
          let hist := getArrHist st.docHistory d
          let aVer := RxDBVerifyCore.AssumedVersion.resolveAssumedVersion hist aVal asm.updatedAtTicks asm.isDeleted mismatchVer
          s!"[ver |-> {aVer}, val |-> {aVal}, isDeleted |-> {tlaBool asm.isDeleted}]"
      let rowStr :=
        s!"[docId |-> {d}, assumed |-> {assumedStr}, newVal |-> {newVal}, del |-> {tlaBool row.isDeleted}, topics |-> {tlaSet (topics.map tlaStr)}]"
      (rowStr, (d, newVal, row.isDeleted))
    let batchStrs := rowOut.map Prod.fst
    let candidates := rowOut.map Prod.snd
    let confStrs := confIds.map fun raw => toString (lookupStrId docMap raw)
    let createStrs := createIds.map fun raw => toString (lookupStrId docMap raw)
    let updateStrs := updateIds.map fun raw => toString (lookupStrId docMap raw)
    let staged' := setStaged st.stagedByClient client (if confIds.isEmpty then candidates else [])
    let line :=
      s!"[action |-> \"PushCategorize\", client |-> {tlaStr client}, batch |-> {tlaSeq batchStrs}, conflictIds |-> {tlaSet confStrs}, createIds |-> {tlaSeq createStrs}, updateIds |-> {tlaSeq updateStrs}]"
    { st with stagedByClient := staged', revEvents := line :: st.revEvents }
  | .pushWriteDenied client staged =>
    let stagedStrs := staged.map fun raw => toString (lookupStrId docMap raw)
    let (_, staged') := popStaged st.stagedByClient client
    let line :=
      s!"[action |-> \"PushWriteDenied\", client |-> {tlaStr client}, stagedWrites |-> {tlaSeq stagedStrs}]"
    { st with stagedByClient := staged', revEvents := line :: st.revEvents }
  | .pushApply client staged =>
    let stagedStrs := staged.map fun raw => toString (lookupStrId docMap raw)
    let line :=
      s!"[action |-> \"PushApply\", client |-> {tlaStr client}, stagedWrites |-> {tlaSeq stagedStrs}]"
    { st with revEvents := line :: st.revEvents }
  | .pushCommit client (.committed commitRawTicks) =>
    let commitTs := lookupNatId tsMap commitRawTicks
    let (rows, staged') := popStaged st.stagedByClient client
    let (vers', hists') := rows.foldl (fun (acc : Array Nat × Array (List RxDBVerifyCore.HistoryEntry)) row =>
      let (d, newVal, isDel) := row
      let nextVer := getArrNat acc.1 d + 1
      let vArr := acc.1.setIfInBounds d nextVer
      let curHist := getArrHist acc.2 d
      let hArr := acc.2.setIfInBounds d (curHist ++ [(newVal, commitRawTicks, isDel, nextVer)])
      (vArr, hArr)) (st.docCurrentVer, st.docHistory)
    let line :=
      s!"[action |-> \"PushCommit\", client |-> {tlaStr client}, outcome |-> \"Committed\", commitTs |-> {commitTs}, returnedConflictIds |-> " ++ "{}]"
    { st with
      docCurrentVer := vers'
      docHistory := hists'
      stagedByClient := staged'
      revEvents := line :: st.revEvents }
  | .pushCommit client (.occConflict retIds) =>
    let (_, staged') := popStaged st.stagedByClient client
    let retStrs := retIds.map fun raw => toString (lookupStrId docMap raw)
    let line :=
      s!"[action |-> \"PushCommit\", client |-> {tlaStr client}, outcome |-> \"OccConflict\", commitTs |-> 0, returnedConflictIds |-> {tlaSet retStrs}]"
    { st with stagedByClient := staged', revEvents := line :: st.revEvents }
  | .subscriptionBroadcast docs =>
    let docsTla := docs.map fun doc =>
      let d := lookupStrId docMap doc.docId
      let val := lookupStrId valMap doc.value
      let topics := sortStrs doc.topics
      let ver := max (getArrNat st.docCurrentVer d) 1
      s!"[id |-> {d}, ver |-> {ver}, val |-> {val}, isDeleted |-> {tlaBool doc.isDeleted}, topics |-> {tlaSet (topics.map tlaStr)}]"
    let line := s!"[action |-> \"SubscriptionBroadcast\", docs |-> {tlaSet docsTla}]"
    { st with revEvents := line :: st.revEvents }
  | .deliverSubscription client docs =>
    let docsTla := docs.map fun doc =>
      let d := lookupStrId docMap doc.docId
      let topics := sortStrs doc.topics
      s!"[id |-> {d}, topics |-> {tlaSet (topics.map tlaStr)}]"
    let line :=
      s!"[action |-> \"DeliverSubscription\", client |-> {tlaStr client}, deliveredDocs |-> {tlaSet docsTla}]"
    { st with revEvents := line :: st.revEvents }
  | .uncommittedTxBegin docId stampedRawTicks =>
    let d := lookupStrId docMap docId
    let stampedTs := lookupNatId tsMap stampedRawTicks
    let open' := st.openUncommitted.setIfInBounds d (some stampedRawTicks)
    let line := s!"[action |-> \"UncommittedTxBegin\", docId |-> {d}, stampedTs |-> {stampedTs}]"
    { st with openUncommitted := open', revEvents := line :: st.revEvents }
  | .uncommittedTxCommit docId newVal isDel topics =>
    let d := lookupStrId docMap docId
    let v := lookupStrId valMap newVal
    let sortedT := sortStrs topics
    let rawTicks? := getArrOptNat st.openUncommitted d
    let open' := st.openUncommitted.setIfInBounds d none
    let (vers', hists') := match rawTicks? with
      | none => (st.docCurrentVer, st.docHistory)
      | some rawTicks =>
        let nextVer := getArrNat st.docCurrentVer d + 1
        let vArr := st.docCurrentVer.setIfInBounds d nextVer
        let curHist := getArrHist st.docHistory d
        let hArr := st.docHistory.setIfInBounds d (curHist ++ [(v, rawTicks, isDel, nextVer)])
        (vArr, hArr)
    let line :=
      s!"[action |-> \"UncommittedTxCommit\", docId |-> {d}, newVal |-> {v}, del |-> {tlaBool isDel}, topics |-> {tlaSet (sortedT.map tlaStr)}]"
    { st with
      docCurrentVer := vers'
      docHistory := hists'
      openUncommitted := open'
      revEvents := line :: st.revEvents }

def caseExpr (arms : List (String × String)) (defaultExpr : String) : String :=
  if arms.isEmpty then
    defaultExpr
  else
    let rendered := arms.map fun (k, v) => s!"c = {tlaStr k} -> {v}"
    "CASE " ++ "\n      [] ".intercalate rendered ++ s!"\n      [] OTHER -> {defaultExpr}"

def buildStoreCases (entries : Array (Option String)) (d count : Nat) (acc : List String) :
    List String :=
  match count with
  | 0 => acc.reverse
  | n + 1 =>
    let acc' := match getArrOptStr entries d with
      | some expr => s!"IF d = {d} THEN {expr}" :: acc
      | none => acc
    buildStoreCases entries (d + 1) n acc'

def translateTrace (tr : ParsedTrace) : String :=
  let dom := collectDomains tr
  let docPairs0 := RxDBVerifyCore.Compress.compressOrdinals dom.docIds
  let docPairs := if docPairs0.isEmpty then [("__sentinel__", 1)] else docPairs0
  let docMap := docPairs.toArray
  let tickPairs := RxDBVerifyCore.Compress.compressTicks dom.ticks
  let tsMap := tickPairs.toArray
  let maxClock := max tickPairs.length 1
  let valPairs := RxDBVerifyCore.Compress.compressOrdinals dom.values
  let valMap := valPairs.toArray
  let maxVal := max valPairs.length 1
  let sortedTopics := sortStrs dom.topics
  let docCount := docPairs.length
  let maxVer := tr.initialDocuments.length + countVersionEvents tr.events + 3
  let mismatchVer := maxVer
  let initVers0 : Array Nat := Array.replicate (docCount + 1) 0
  let initHist0 : Array (List RxDBVerifyCore.HistoryEntry) := Array.replicate (docCount + 1) []
  let initStore0 : Array (Option String) := Array.replicate (docCount + 1) none
  let (initVers, initHist, initStoreArr, initClock) :=
    tr.initialDocuments.foldl (fun (acc : Array Nat × Array (List RxDBVerifyCore.HistoryEntry) × Array (Option String) × Nat) doc =>
      let (vers, hists, storeArr, clk) := acc
      let d := lookupStrId docMap doc.docId
      let ts := lookupNatId tsMap doc.updatedAtTicks
      let val := lookupStrId valMap doc.value
      let topics := sortStrs doc.topics
      let vers' := vers.setIfInBounds d 1
      let hists' := hists.setIfInBounds d [(val, doc.updatedAtTicks, doc.isDeleted, 1)]
      let entry :=
        s!"[ver |-> 1, baseVer |-> 0, prevVer |-> 0, val |-> {val}, isDeleted |-> {tlaBool doc.isDeleted}, updatedAt |-> {ts}, topics |-> {tlaSet (topics.map tlaStr)}]"
      let storeArr' := storeArr.setIfInBounds d (some entry)
      (vers', hists', storeArr', max clk ts))
      (initVers0, initHist0, initStore0, 0)
  let st0 : ReplayState :=
    { docCurrentVer := initVers
      docHistory := initHist
      stagedByClient := []
      openUncommitted := Array.replicate (docCount + 1) none
      revEvents := [] }
  let finalSt := tr.events.foldl (stepEvent docMap tsMap valMap mismatchVer) st0
  let tlaEvents := finalSt.revEvents.reverse
  let sortedClientNames := sortStrs (tr.clients.map (·.name))
  let clientCfgOf (name : String) : ClientCfg :=
    (findClient? tr.clients name).getD
      { name := name, perms := [], pull := false, subscriber := false, subTopics := [], subUnfiltered := false }
  let pullClients := sortedClientNames.filter fun c => (clientCfgOf c).pull
  let subscribers := sortedClientNames.filter fun c => (clientCfgOf c).subscriber
  let permsCase := caseExpr
    (sortedClientNames.map fun c => (c, tlaSet ((sortStrs (clientCfgOf c).perms).map tlaStr)))
    "{}"
  let subTopicsCase := caseExpr
    (sortedClientNames.map fun c => (c, tlaSet ((sortStrs (clientCfgOf c).subTopics).map tlaStr)))
    "{}"
  let subUnfilteredCase := caseExpr
    (sortedClientNames.map fun c => (c, tlaBool (clientCfgOf c).subUnfiltered))
    "FALSE"
  let storeCases := buildStoreCases initStoreArr 1 docCount []
  let initStoreExpr :=
    if storeCases.isEmpty then
      "[d \\in DocIds |-> NoDoc]"
    else
      "[d \\in DocIds |-> " ++ " ELSE ".intercalate storeCases ++ " ELSE NoDoc]"
  let initCpOf (c : String) : Option CpSpec :=
    (tr.initialCheckpoints.find? fun kv => kv.1 == c).bind Prod.snd
  let initCpArms := pullClients.map fun c => s!"c = {tlaStr c} -> {formatCp docMap tsMap (initCpOf c)}"
  let initCpExpr :=
    if initCpArms.isEmpty then
      "[c \\in PullClients |-> ZeroCp]"
    else
      "[c \\in PullClients |-> CASE " ++ " [] ".intercalate initCpArms ++ " [] OTHER -> ZeroCp]"
  let initPulledVerExpr :=
    "[c \\in PullClients |-> [d \\in DocIds |-> IF InitStore[d] # NoDoc /\\ CpLeq([updatedAt |-> InitStore[d].updatedAt, id |-> d], InitClientCp[c]) THEN InitStore[d].ver ELSE 0]]"
  let initClientLocalExpr :=
    "[c \\in PullClients |-> [d \\in DocIds |-> IF InitStore[d] # NoDoc /\\ CpLeq([updatedAt |-> InitStore[d].updatedAt, id |-> d], InitClientCp[c]) THEN ClientDoc(InitStore[d]) ELSE NoDoc]]"
  let eventsBlock := ",\n    ".intercalate tlaEvents
  let lines : List String :=
    [ "------------------------------ MODULE TraceData ------------------------------"
    , s!"(* Auto-generated deterministically from scenario: {tr.scenario} *)"
    , "EXTENDS Naturals, Sequences, FiniteSets, RxDBReplicationCore"
    , ""
    , s!"DocIds == 1..{docCount}"
    , s!"Clients == {tlaSet (sortedClientNames.map tlaStr)}"
    , s!"PullClients == {tlaSet (pullClients.map tlaStr)}"
    , s!"Subscribers == {tlaSet (subscribers.map tlaStr)}"
    , s!"Topics == {tlaSet (sortedTopics.map tlaStr)}"
    , s!"MaxClock == {maxClock}"
    , s!"MaxVer == {maxVer}"
    , s!"MaxVal == {maxVal}"
    , ""
    , "ClientPerms(c) =="
    , s!"    {permsCase}"
    , ""
    , "ClientSubTopics(c) =="
    , s!"    {subTopicsCase}"
    , ""
    , "ClientSubUnfiltered(c) =="
    , s!"    {subUnfilteredCase}"
    , ""
    , s!"InitStore == {initStoreExpr}"
    , s!"InitClock == {initClock}"
    , s!"InitClientCp == {initCpExpr}"
    , s!"InitPulledVer == {initPulledVerExpr}"
    , s!"InitClientLocal == {initClientLocalExpr}"
    , ""
    , "Trace == <<"
    , s!"    {eventsBlock}"
    , ">>"
    , ""
    , "============================================================================="
    , "" ]
  "\n".intercalate lines

def parseAndTranslateTrace (rawBytes : ByteArray) (traceLabel : String) :
    Except String (String × Nat × String) := do
  let parsed ← parseTrace rawBytes traceLabel
  .ok (parsed.scenario, parsed.events.length, translateTrace parsed)

end RxDBVerifyCLI.TraceTranslate
