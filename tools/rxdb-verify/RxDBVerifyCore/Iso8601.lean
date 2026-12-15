module

public section

namespace RxDBVerifyCore.Iso8601

@[expose] def isLeapYear (y : Nat) : Bool :=
  y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)

@[expose] def daysInMonth (y m : Nat) : Nat :=
  match m with
  | 1 | 3 | 5 | 7 | 8 | 10 | 12 => 31
  | 4 | 6 | 9 | 11 => 30
  | 2 => if isLeapYear y then 29 else 28
  | _ => 0

@[expose] def daysBeforeMonth (y m : Nat) : Nat :=
  let leap := if isLeapYear y then 1 else 0
  match m with
  | 1 => 0
  | 2 => 31
  | 3 => 59 + leap
  | 4 => 90 + leap
  | 5 => 120 + leap
  | 6 => 151 + leap
  | 7 => 181 + leap
  | 8 => 212 + leap
  | 9 => 243 + leap
  | 10 => 273 + leap
  | 11 => 304 + leap
  | 12 => 334 + leap
  | _ => 0

@[expose] def daysBeforeYear (y : Nat) : Nat :=
  let ym := y - 1
  ym * 365 + ym / 4 - ym / 100 + ym / 400

@[expose] def maxUtcSeconds : Nat := 315537897599

@[expose] def parseDigit (c : Char) : Option Nat :=
  let n := c.toNat
  if 48 ≤ n && n ≤ 57 then some (n - 48) else none

@[expose] def parse2 (c1 c2 : Char) : Option Nat :=
  match parseDigit c1, parseDigit c2 with
  | some d1, some d2 => some (d1 * 10 + d2)
  | _, _ => none

@[expose] def parse4 (c1 c2 c3 c4 : Char) : Option Nat :=
  match parseDigit c1, parseDigit c2, parseDigit c3, parseDigit c4 with
  | some d1, some d2, some d3, some d4 => some (d1 * 1000 + d2 * 100 + d3 * 10 + d4)
  | _, _, _, _ => none

@[expose] def takeDigits : List Char → List Nat × List Char
  | [] => ([], [])
  | c :: cs =>
    match parseDigit c with
    | some d =>
      let res := takeDigits cs
      (d :: res.1, res.2)
    | none => ([], c :: cs)

@[expose] def fracTicksGo (acc : Nat) : Nat → List Nat → Nat
  | 0, _ => acc
  | r + 1, [] => fracTicksGo (acc * 10) r []
  | r + 1, d :: ds => fracTicksGo (acc * 10 + d) r ds

@[expose] def fracDigitsToTicks (ds : List Nat) : Nat :=
  fracTicksGo 0 7 ds

@[expose] def parseOffsetSeconds : List Char → Option Int
  | ['Z'] => some 0
  | ['z'] => some 0
  | ['+', h1, h2, ':', m1, m2] =>
    match parse2 h1 h2, parse2 m1 m2 with
    | some h, some m =>
      if m < 60 && (h < 14 || (h == 14 && m == 0)) then
        some (Int.ofNat (h * 3600 + m * 60))
      else
        none
    | _, _ => none
  | ['-', h1, h2, ':', m1, m2] =>
    match parse2 h1 h2, parse2 m1 m2 with
    | some h, some m =>
      if m < 60 && (h < 14 || (h == 14 && m == 0)) then
        some (-Int.ofNat (h * 3600 + m * 60))
      else
        none
    | _, _ => none
  | _ => none

@[expose] def parseFracAndOffset : List Char → Option (List Nat × Int)
  | '.' :: rest =>
    let res := takeDigits rest
    if 1 ≤ res.1.length && res.1.length ≤ 7 then
      match parseOffsetSeconds res.2 with
      | some off => some (res.1, off)
      | none => none
    else
      none
  | rest =>
    match parseOffsetSeconds rest with
    | some off => some ([], off)
    | none => none

@[expose, noinline] def parseIso8601UtcTicks (s : String) : Option Nat :=
  match s.toList with
  | y1 :: y2 :: y3 :: y4 :: '-' :: mo1 :: mo2 :: '-' :: d1 :: d2 :: sep ::
      h1 :: h2 :: ':' :: mi1 :: mi2 :: ':' :: s1 :: s2 :: rest =>
    if sep != 'T' && sep != 't' then
      none
    else
      match parse4 y1 y2 y3 y4, parse2 mo1 mo2, parse2 d1 d2,
          parse2 h1 h2, parse2 mi1 mi2, parse2 s1 s2, parseFracAndOffset rest with
      | some year, some month, some day, some hour, some minute, some second, some (frac, offSec) =>
        if 1 ≤ year && year ≤ 9999 && 1 ≤ month && month ≤ 12 &&
            1 ≤ day && day ≤ daysInMonth year month &&
            hour < 24 && minute < 60 && second < 60 then
          let localSec : Int :=
            Int.ofNat ((daysBeforeYear year + daysBeforeMonth year month + (day - 1)) * 86400 +
              hour * 3600 + minute * 60 + second)
          let utcSec : Int := localSec - offSec
          if 0 ≤ utcSec && utcSec ≤ Int.ofNat maxUtcSeconds then
            some (utcSec.toNat * 10000000 + fracDigitsToTicks frac)
          else
            none
        else
          none
      | _, _, _, _, _, _, _ => none
  | _ => none

end RxDBVerifyCore.Iso8601
