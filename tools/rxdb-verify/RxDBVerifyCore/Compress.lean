module

public section

namespace RxDBVerifyCore.Compress

@[expose] def insertSortedStr (x : String) : List String → List String
  | [] => [x]
  | y :: ys =>
    if x < y then
      x :: y :: ys
    else if x == y then
      y :: ys
    else
      y :: insertSortedStr x ys

@[expose] def sortDedupStr : List String → List String
  | [] => []
  | x :: xs => insertSortedStr x (sortDedupStr xs)

@[expose, noinline] def compressOrdinals (xs : List String) : List (String × Nat) :=
  let ys := sortDedupStr xs
  ys.zip (List.range' 1 ys.length)

@[expose] def insertSortedNat (x : Nat) : List Nat → List Nat
  | [] => [x]
  | y :: ys =>
    if x < y then
      x :: y :: ys
    else if x == y then
      y :: ys
    else
      y :: insertSortedNat x ys

@[expose] def sortDedupNat : List Nat → List Nat
  | [] => []
  | x :: xs => insertSortedNat x (sortDedupNat xs)

@[expose, noinline] def compressTicks (xs : List Nat) : List (Nat × Nat) :=
  let ys := sortDedupNat xs
  ys.zip (List.range' 1 ys.length)

end RxDBVerifyCore.Compress
