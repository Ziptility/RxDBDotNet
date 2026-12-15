module

public section

namespace RxDBVerifyCore.Compress

@[expose] def mergeDedupGo {α : Type} (ltb eqb : α → α → Bool) :
    Nat → List α → List α → List α → List α
  | _, [], ys, acc => acc.reverseAux ys
  | _, xs, [], acc => acc.reverseAux xs
  | 0, xs, ys, acc => acc.reverseAux (xs ++ ys)
  | fuel + 1, x :: xs, y :: ys, acc =>
    if ltb x y then
      mergeDedupGo ltb eqb fuel xs (y :: ys) (x :: acc)
    else if eqb x y then
      mergeDedupGo ltb eqb fuel xs ys (x :: acc)
    else
      mergeDedupGo ltb eqb fuel (x :: xs) ys (y :: acc)

@[expose] def mergePairsGo {α : Type} (ltb eqb : α → α → Bool) :
    List (List α) → List (List α) → List (List α)
  | [], acc => acc
  | [r], acc => r :: acc
  | r1 :: r2 :: rest, acc =>
    mergePairsGo ltb eqb rest (mergeDedupGo ltb eqb (r1.length + r2.length) r1 r2 [] :: acc)

@[expose] def mergeAllGo {α : Type} (ltb eqb : α → α → Bool) :
    Nat → List (List α) → List α
  | _, [] => []
  | _, [r] => r
  | 0, r :: _ => r
  | fuel + 1, r1 :: r2 :: rest =>
    mergeAllGo ltb eqb fuel (mergePairsGo ltb eqb (r1 :: r2 :: rest) [])

@[expose] def toSingletonsGo {α : Type} : List α → List (List α) → List (List α)
  | [], acc => acc
  | x :: xs, acc => toSingletonsGo xs ([x] :: acc)

@[expose] def sortDedup {α : Type} (ltb eqb : α → α → Bool) (xs : List α) : List α :=
  let runs := toSingletonsGo xs []
  mergeAllGo ltb eqb runs.length runs

@[expose] def zipIndexGo {α : Type} : Nat → List α → List (α × Nat) → List (α × Nat)
  | _, [], acc => acc.reverse
  | n, x :: xs, acc => zipIndexGo (n + 1) xs ((x, n) :: acc)

@[expose] def sortDedupStr (xs : List String) : List String :=
  sortDedup (fun a b => decide (a < b)) (fun a b => a == b) xs

@[expose, noinline] def compressOrdinals (xs : List String) : List (String × Nat) :=
  zipIndexGo 1 (sortDedupStr xs) []

@[expose] def sortDedupNat (xs : List Nat) : List Nat :=
  sortDedup (fun a b => decide (a < b)) (fun a b => a == b) xs

@[expose, noinline] def compressTicks (xs : List Nat) : List (Nat × Nat) :=
  zipIndexGo 1 (sortDedupNat xs) []

end RxDBVerifyCore.Compress
