module

public section

namespace RxDBVerifyCore.TlcOutcome

@[expose] def listContainsSub : List Char → List Char → Bool
  | [], _ => true
  | _ :: _, [] => false
  | needle, c :: cs => needle.isPrefixOf (c :: cs) || listContainsSub needle cs

@[expose] def containsSubstr (needle haystack : String) : Bool :=
  listContainsSub needle.toList haystack.toList

@[expose] def expectedInvariants : List String :=
  [ "TraceTypeOK"
  , "NoUnauthorizedDisclosure"
  , "NoPartialBatchWrite"
  , "NoLostCommittedUpdate"
  , "CheckpointMonotonicity"
  , "NoSkippedDocumentAcrossTies"
  ]

@[expose, noinline] def checkTlcOutcome (expectFailure : Option String) (exitCode : Int)
    (stdout : String) : Bool :=
  match expectFailure with
  | none =>
    exitCode == 0 && containsSubstr "Model checking completed. No error has been found." stdout
  | some "Deadlock" =>
    exitCode == 11 && containsSubstr "Error: Deadlock reached." stdout
  | some "TraceReachedEnd" =>
    exitCode == 13 && containsSubstr "Error: Temporal properties were violated." stdout
  | some inv =>
    expectedInvariants.contains inv &&
    exitCode == 12 &&
    containsSubstr ("Error: Invariant " ++ inv ++ " is violated.") stdout

end RxDBVerifyCore.TlcOutcome
