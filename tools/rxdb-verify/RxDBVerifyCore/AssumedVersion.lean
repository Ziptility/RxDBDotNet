module

public import RxDBVerifyCore.Types

public section

namespace RxDBVerifyCore.AssumedVersion

@[expose] def exactMatch (aVal aRawTicks : Nat) (aIsDel : Bool) (e : HistoryEntry) : Bool :=
  e.1 == aVal && e.2.1 == aRawTicks && e.2.2.1 == aIsDel

@[expose] def msMatch (aVal aRawTicks : Nat) (aIsDel : Bool) (e : HistoryEntry) : Bool :=
  e.1 == aVal && (e.2.1 / 10000) == (aRawTicks / 10000) && e.2.2.1 == aIsDel

@[expose, noinline] def resolveAssumedVersion (history : List HistoryEntry)
    (aVal aRawTicks : Nat) (aIsDel : Bool) (mismatchVer : Nat) : Nat :=
  match history.reverse.find? (exactMatch aVal aRawTicks aIsDel) with
  | some e => e.2.2.2
  | none =>
    if aRawTicks % 10000 == 0 then
      match history.reverse.find? (msMatch aVal aRawTicks aIsDel) with
      | some e => e.2.2.2
      | none => mismatchVer
    else
      mismatchVer

end RxDBVerifyCore.AssumedVersion
