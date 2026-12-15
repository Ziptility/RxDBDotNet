module

public section

namespace RxDBVerifySpecification.Healthy

@[expose] def isAsciiDigit (c : Char) : Bool :=
  '0' ≤ c && c ≤ '9'

@[expose] def isAsciiControl (c : Char) : Bool :=
  c.toNat < 32 || c.toNat == 127

@[expose] def isAsciiSpace (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\n' || c == '\r' || c.toNat == 11 || c.toNat == 12

@[expose] def isSafeTlaChar (c : Char) : Bool :=
  ('A' ≤ c && c ≤ 'Z') ||
  ('a' ≤ c && c ≤ 'z') ||
  ('0' ≤ c && c ≤ '9') ||
  c == '_' || c == '.' || c == ':' || c == '/' || c == '@' || c == '-'

@[expose] def isLeapYear (y : Nat) : Bool :=
  y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)

@[expose] def daysInMonth (y m : Nat) : Nat :=
  match m with
  | 1 => 31
  | 2 => if isLeapYear y then 29 else 28
  | 3 => 31
  | 4 => 30
  | 5 => 31
  | 6 => 30
  | 7 => 31
  | 8 => 31
  | 9 => 30
  | 10 => 31
  | 11 => 30
  | 12 => 31
  | _ => 0

@[expose] def daysBeforeYear (y : Nat) : Nat :=
  let prev := y - 1
  prev * 365 + prev / 4 - prev / 100 + prev / 400

@[expose] def daysBeforeMonth (y m : Nat) : Nat :=
  match m with
  | 1 => 0
  | 2 => 31
  | 3 => if isLeapYear y then 60 else 59
  | 4 => if isLeapYear y then 91 else 90
  | 5 => if isLeapYear y then 121 else 120
  | 6 => if isLeapYear y then 152 else 151
  | 7 => if isLeapYear y then 182 else 181
  | 8 => if isLeapYear y then 213 else 212
  | 9 => if isLeapYear y then 244 else 243
  | 10 => if isLeapYear y then 274 else 273
  | 11 => if isLeapYear y then 305 else 304
  | 12 => if isLeapYear y then 335 else 334
  | _ => 0

@[expose] def maxUtcSeconds : Nat := 315537897599

@[expose] def maxUtcTicks : Nat := 3155378975999999999

@[expose] def digitChar (d : Nat) : Char :=
  Char.ofNat ('0'.toNat + d)

@[expose] def formatFixedDigits (width value : Nat) : List Char :=
  match width with
  | 0 => []
  | w + 1 => formatFixedDigits w (value / 10) ++ [digitChar (value % 10)]

@[expose] def fracTicksGo (acc : Nat) (rem : Nat) : List Nat → Nat
  | [] => acc * 10 ^ rem
  | d :: ds =>
    match rem with
    | 0 => acc
    | r + 1 => fracTicksGo (acc * 10 + d) r ds

@[expose] def fracDigitsToTicks (ds : List Nat) : Nat :=
  fracTicksGo 0 7 ds

inductive IsoOffset where
  | utc (upper : Bool)
  | signed (positive : Bool) (hours : Nat) (minutes : Nat)
  deriving @[expose] DecidableEq

@[expose] def IsoOffset.valid : IsoOffset → Prop
  | .utc _ => True
  | .signed _ h m => m < 60 ∧ (h < 14 ∨ (h = 14 ∧ m = 0))

@[expose] def IsoOffset.offsetSeconds : IsoOffset → Int
  | .utc _ => 0
  | .signed true h m => Int.ofNat (h * 3600 + m * 60)
  | .signed false h m => -Int.ofNat (h * 3600 + m * 60)

@[expose] def IsoOffset.formatChars : IsoOffset → List Char
  | .utc true => ['Z']
  | .utc false => ['z']
  | .signed positive h m =>
    (if positive then '+' else '-') ::
      (formatFixedDigits 2 h ++ (':' :: formatFixedDigits 2 m))

structure CalendarInstant where
  year : Nat
  month : Nat
  day : Nat
  upperT : Bool
  hour : Nat
  minute : Nat
  second : Nat
  fracDigits : List Nat
  offset : IsoOffset
  yearValid : 1 ≤ year ∧ year ≤ 9999
  monthValid : 1 ≤ month ∧ month ≤ 12
  dayValid : 1 ≤ day ∧ day ≤ daysInMonth year month
  hourValid : hour < 24
  minuteValid : minute < 60
  secondValid : second < 60
  fracLenValid : fracDigits.length ≤ 7
  fracDigitsValid : ∀ d ∈ fracDigits, d < 10
  offsetValid : offset.valid
  utcInRange :
    let localSec : Int :=
      Int.ofNat ((daysBeforeYear year + daysBeforeMonth year month + (day - 1)) * 86400 +
        hour * 3600 + minute * 60 + second)
    let utcSec : Int := localSec - offset.offsetSeconds
    0 ≤ utcSec ∧ utcSec ≤ Int.ofNat maxUtcSeconds

@[expose] def CalendarInstant.utcSeconds (inst : CalendarInstant) : Nat :=
  let localSec : Int :=
    Int.ofNat ((daysBeforeYear inst.year + daysBeforeMonth inst.year inst.month + (inst.day - 1)) * 86400 +
      inst.hour * 3600 + inst.minute * 60 + inst.second)
  (localSec - inst.offset.offsetSeconds).toNat

@[expose] def CalendarInstant.utcTicks (inst : CalendarInstant) : Nat :=
  inst.utcSeconds * 10000000 + fracDigitsToTicks inst.fracDigits

@[expose] def CalendarInstant.formatChars (inst : CalendarInstant) : List Char :=
  let fracPart :=
    match inst.fracDigits with
    | [] => []
    | ds => '.' :: ds.map digitChar
  formatFixedDigits 4 inst.year ++
  ['-'] ++ formatFixedDigits 2 inst.month ++
  ['-'] ++ formatFixedDigits 2 inst.day ++
  [if inst.upperT then 'T' else 't'] ++
  formatFixedDigits 2 inst.hour ++
  [':'] ++ formatFixedDigits 2 inst.minute ++
  [':'] ++ formatFixedDigits 2 inst.second ++
  fracPart ++
  inst.offset.formatChars

@[expose] def CalendarInstant.format (inst : CalendarInstant) : String :=
  String.ofList inst.formatChars

@[expose] def HealthyIso8601 (s : String) : Prop :=
  ∃ inst : CalendarInstant, inst.format = s

@[expose] def joinSlash : List (List Char) → List Char
  | [] => []
  | [seg] => seg
  | seg :: rest => seg ++ ('/' :: joinSlash rest)

@[expose] def HealthyPathSeg (seg : List Char) : Prop :=
  seg ≠ [] ∧
  seg ≠ ['.'] ∧
  seg ≠ ['.', '.'] ∧
  ∀ c ∈ seg, c ≠ '/' ∧ c ≠ '\\' ∧ isAsciiControl c = false

@[expose] def HealthyCliPath (allowTrailing : Bool) (s : String) : Prop :=
  ∃ (isAbs : Bool) (hasTrail : Bool) (segs : List (List Char)),
    (hasTrail = true → allowTrailing = true) ∧
    segs ≠ [] ∧
    (∀ seg ∈ segs, HealthyPathSeg seg) ∧
    let body := (if isAbs then ['/'] else []) ++ joinSlash segs ++ (if hasTrail then ['/'] else [])
    s = String.ofList body ∧
    (∀ c, body.head? = some c → isAsciiSpace c = false) ∧
    (∀ c, body.getLast? = some c → isAsciiSpace c = false)

@[expose] def HealthyTlaIdent (allowEmpty : Bool) (s : String) : Prop :=
  (allowEmpty = true ∨ s.toList ≠ []) ∧
  s.toList.length ≤ 128 ∧
  ∀ c ∈ s.toList, isSafeTlaChar c = true

@[expose] def listContainsSub : List Char → List Char → Bool
  | [], _ => true
  | _ :: _, [] => false
  | needle, c :: cs => needle.isPrefixOf (c :: cs) || listContainsSub needle cs

@[expose] def HasSubstr (needle haystack : String) : Prop :=
  listContainsSub needle.toList haystack.toList = true

@[expose] def expectedInvariants : List String :=
  [ "TraceTypeOK"
  , "NoUnauthorizedDisclosure"
  , "NoPartialBatchWrite"
  , "NoLostCommittedUpdate"
  , "CheckpointMonotonicity"
  , "NoSkippedDocumentAcrossTies"
  ]

@[expose] def HealthyTlcOutcome (expectFailure : Option String) (exitCode : Int) (stdout : String) : Prop :=
  match expectFailure with
  | none =>
    exitCode = 0 ∧ HasSubstr "Model checking completed. No error has been found." stdout
  | some "Deadlock" =>
    exitCode = 11 ∧ HasSubstr "Error: Deadlock reached." stdout
  | some "TraceReachedEnd" =>
    exitCode = 13 ∧ HasSubstr "Error: Temporal properties were violated." stdout
  | some inv =>
    inv ∈ expectedInvariants ∧
    exitCode = 12 ∧
    HasSubstr ("Error: Invariant " ++ inv ++ " is violated.") stdout

end RxDBVerifySpecification.Healthy
