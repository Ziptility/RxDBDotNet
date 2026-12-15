module

public import LeanIntent.Record

public section

namespace RxDBVerifySpecification.BlindSecondModel

open LeanIntent

namespace BlindIso8601

inductive TzDesignator where
  | utcUpper
  | utcLower
  | offset (neg : Bool) (hours : Nat) (minutes : Nat)

structure IsoTimestamp where
  year : Nat
  month : Nat
  day : Nat
  hour : Nat
  minute : Nat
  second : Nat
  fracDigits : Option (List Nat)
  tz : TzDesignator

@[expose] def ticksPerMillisecond : Nat := 10000

@[expose] def ticksPerSecond : Nat := 10000000

@[expose] def ticksPerMinute : Nat := 60 * ticksPerSecond

@[expose] def ticksPerHour : Nat := 60 * ticksPerMinute

@[expose] def ticksPerDay : Nat := 24 * ticksPerHour

@[expose] def maxUtcTicks : Nat := 3155378975999999999

@[expose] def isLeapYear (y : Nat) : Bool :=
  (y % 4 == 0 && y % 100 != 0) || y % 400 == 0

@[expose] def daysInMonth (y m : Nat) : Nat :=
  match m with
  | 1 | 3 | 5 | 7 | 8 | 10 | 12 => 31
  | 4 | 6 | 9 | 11 => 30
  | 2 => if isLeapYear y then 29 else 28
  | _ => 0

@[expose] def daysBeforeMonth (y : Nat) : Nat → Nat
  | 0 => 0
  | 1 => 0
  | m + 1 => daysBeforeMonth y m + daysInMonth y m

@[expose] def daysBeforeYear (y : Nat) : Nat :=
  let p := y - 1
  p * 365 + p / 4 - p / 100 + p / 400

@[expose] def totalDays (y m d : Nat) : Nat :=
  daysBeforeYear y + daysBeforeMonth y m + (d - 1)

@[expose] def digitsVal : List Nat → Nat
  | [] => 0
  | d :: ds => d * (10 ^ ds.length) + digitsVal ds

@[expose] def fracTicks : Option (List Nat) → Nat
  | none => 0
  | some ds => digitsVal ds * (10 ^ (7 - ds.length))

@[expose] def localTicks (ts : IsoTimestamp) : Nat :=
  totalDays ts.year ts.month ts.day * ticksPerDay
    + ts.hour * ticksPerHour
    + ts.minute * ticksPerMinute
    + ts.second * ticksPerSecond
    + fracTicks ts.fracDigits

@[expose] def tzOffsetTicks : TzDesignator → Int
  | .utcUpper => 0
  | .utcLower => 0
  | .offset neg h m =>
    let mag : Int := Int.ofNat ((h * 60 + m) * ticksPerMinute)
    if neg then -mag else mag

@[expose] def utcTicksInt (ts : IsoTimestamp) : Int :=
  Int.ofNat (localTicks ts) - tzOffsetTicks ts.tz

@[expose] def digitStr : Nat → String
  | 0 => "0"
  | 1 => "1"
  | 2 => "2"
  | 3 => "3"
  | 4 => "4"
  | 5 => "5"
  | 6 => "6"
  | 7 => "7"
  | 8 => "8"
  | _ => "9"

@[expose] def pad2 (n : Nat) : String :=
  digitStr (n / 10) ++ digitStr (n % 10)

@[expose] def pad4 (n : Nat) : String :=
  pad2 (n / 100) ++ pad2 (n % 100)

@[expose] def digitsStr : List Nat → String
  | [] => ""
  | d :: ds => digitStr d ++ digitsStr ds

@[expose] def formatFrac : Option (List Nat) → String
  | none => ""
  | some ds => "." ++ digitsStr ds

@[expose] def formatTz : TzDesignator → String
  | .utcUpper => "Z"
  | .utcLower => "z"
  | .offset neg h m => (if neg then "-" else "+") ++ pad2 h ++ ":" ++ pad2 m

@[expose] def formatTimestamp (ts : IsoTimestamp) : String :=
  pad4 ts.year ++ "-" ++ pad2 ts.month ++ "-" ++ pad2 ts.day ++ "T"
    ++ pad2 ts.hour ++ ":" ++ pad2 ts.minute ++ ":" ++ pad2 ts.second
    ++ formatFrac ts.fracDigits ++ formatTz ts.tz

@[expose] def ValidDate (y m d : Nat) : Prop :=
  1 ≤ y ∧ y ≤ 9999 ∧ 1 ≤ m ∧ m ≤ 12 ∧ 1 ≤ d ∧ d ≤ daysInMonth y m

@[expose] def ValidTime (h m s : Nat) : Prop :=
  h ≤ 23 ∧ m ≤ 59 ∧ s ≤ 59

@[expose] def ValidFraction : Option (List Nat) → Prop
  | none => True
  | some ds => 1 ≤ ds.length ∧ ds.length ≤ 7 ∧ ∀ d ∈ ds, d ≤ 9

@[expose] def ValidTz : TzDesignator → Prop
  | .utcUpper => True
  | .utcLower => True
  | .offset _ h m => m ≤ 59 ∧ h * 60 + m ≤ 14 * 60

@[expose] def ValidSyntax (ts : IsoTimestamp) : Prop :=
  ValidDate ts.year ts.month ts.day
    ∧ ValidTime ts.hour ts.minute ts.second
    ∧ ValidFraction ts.fracDigits
    ∧ ValidTz ts.tz

@[expose] def InUtcRange (t : Int) : Prop :=
  (0 : Int) ≤ t ∧ t ≤ Int.ofNat maxUtcTicks

@[expose] def ValidUtcTicks (ts : IsoTimestamp) (ticks : Nat) : Prop :=
  Int.ofNat ticks = utcTicksInt ts ∧ ticks ≤ maxUtcTicks

@[expose] def ValidIso8601String (s : String) : Prop :=
  ∃ ts ticks, ValidSyntax ts ∧ formatTimestamp ts = s ∧ ValidUtcTicks ts ticks

@[expose] def MillisecondAligned : Option (List Nat) → Prop
  | none => True
  | some ds => ds.length ≤ 3

@[expose] def blindIso8601Record : IntentRecord (String → Option Nat) :=
  { shape := .function String (fun _ => Option Nat)
    dom := []
    props :=
      [ { name := "accepts_valid_exact_ticks"
          holds := fun f =>
            ∀ ts ticks, ValidSyntax ts → ValidUtcTicks ts ticks →
              f (formatTimestamp ts) = some ticks }
      , { name := "sound_parse"
          holds := fun f =>
            ∀ s ticks, f s = some ticks →
              ∃ ts, ValidSyntax ts ∧ formatTimestamp ts = s ∧ ValidUtcTicks ts ticks }
      , { name := "refuses_invalid_or_out_of_range"
          holds := fun f =>
            ∀ s, ¬ ValidIso8601String s → f s = none }
      , { name := "refuses_utc_shift_out_of_range"
          holds := fun f =>
            ∀ ts, ValidSyntax ts → ¬ InUtcRange (utcTicksInt ts) →
              f (formatTimestamp ts) = none }
      , { name := "epoch_and_max_anchors"
          holds := fun f =>
            f "0001-01-01T00:00:00Z" = some 0
              ∧ f "9999-12-31T23:59:59.9999999Z" = some maxUtcTicks }
      , { name := "utc_instant_equivalence"
          holds := fun f =>
            ∀ ts₁ ts₂, ValidSyntax ts₁ → ValidSyntax ts₂ →
              InUtcRange (utcTicksInt ts₁) → utcTicksInt ts₁ = utcTicksInt ts₂ →
                f (formatTimestamp ts₁) = f (formatTimestamp ts₂) }
      , { name := "strict_utc_order_preserved"
          holds := fun f =>
            ∀ ts₁ ts₂, ValidSyntax ts₁ → ValidSyntax ts₂ →
              InUtcRange (utcTicksInt ts₁) → InUtcRange (utcTicksInt ts₂) →
              utcTicksInt ts₁ < utcTicksInt ts₂ →
                ∃ t₁ t₂, f (formatTimestamp ts₁) = some t₁
                  ∧ f (formatTimestamp ts₂) = some t₂ ∧ t₁ < t₂ }
      , { name := "millisecond_precision_alignment"
          holds := fun f =>
            ∀ ts, ValidSyntax ts → InUtcRange (utcTicksInt ts) →
              MillisecondAligned ts.fracDigits →
                ∃ ticks, f (formatTimestamp ts) = some ticks
                  ∧ ticks % ticksPerMillisecond = 0 }
      ]
    vocab :=
      [ { name := "IsLeapYear"
          Arg := Nat
          holds := fun y => isLeapYear y = true }
      , { name := "ValidDate"
          Arg := Nat × Nat × Nat
          holds := fun (y, m, d) => ValidDate y m d }
      , { name := "ValidTime"
          Arg := Nat × Nat × Nat
          holds := fun (h, m, s) => ValidTime h m s }
      , { name := "ValidFraction"
          Arg := Option (List Nat)
          holds := ValidFraction }
      , { name := "ValidTz"
          Arg := TzDesignator
          holds := ValidTz }
      , { name := "ValidSyntax"
          Arg := IsoTimestamp
          holds := ValidSyntax }
      , { name := "InUtcRange"
          Arg := Int
          holds := InUtcRange }
      , { name := "ValidUtcTicks"
          Arg := IsoTimestamp × Nat
          holds := fun (ts, ticks) => ValidUtcTicks ts ticks }
      , { name := "ValidIso8601String"
          Arg := String
          holds := ValidIso8601String }
      , { name := "MillisecondAligned"
          Arg := Option (List Nat)
          holds := MillisecondAligned }
      ] }

end BlindIso8601

namespace BlindCliPath

@[expose] def splitSlash : List Char → List (List Char)
  | [] => [[]]
  | c :: cs =>
    if c = '/' then
      [] :: splitSlash cs
    else
      match splitSlash cs with
      | [] => [[c]]
      | seg :: rest => (c :: seg) :: rest

@[expose] def hasTraversalSegment (s : String) : Prop :=
  ['.'] ∈ splitSlash s.toList ∨ ['.', '.'] ∈ splitSlash s.toList

@[expose] def hasDoubleSlashChars : List Char → Prop
  | [] => False
  | c :: cs => (c = '/' ∧ cs.head? = some '/') ∨ hasDoubleSlashChars cs

@[expose] def hasDoubleSlash (s : String) : Prop :=
  hasDoubleSlashChars s.toList

@[expose] def hasBackslash (s : String) : Prop :=
  '\\' ∈ s.toList

@[expose] def isAsciiControl (c : Char) : Prop :=
  c.toNat < 32 ∨ c.toNat = 127

@[expose] def hasAsciiControl (s : String) : Prop :=
  ∃ c ∈ s.toList, isAsciiControl c

@[expose] def isAsciiWhitespace (c : Char) : Prop :=
  c = ' ' ∨ (9 ≤ c.toNat ∧ c.toNat ≤ 13)

@[expose] def hasEdgeAsciiWhitespace (s : String) : Prop :=
  (∃ c, s.toList.head? = some c ∧ isAsciiWhitespace c) ∨
  (∃ c, s.toList.getLast? = some c ∧ isAsciiWhitespace c)

@[expose] def hasTrailingSlash (s : String) : Prop :=
  s.toList.getLast? = some '/'

@[expose] def validCliPath (allowTrailing : Bool) (s : String) : Prop :=
  s ≠ "" ∧
  ¬ hasTraversalSegment s ∧
  ¬ hasDoubleSlash s ∧
  ¬ hasBackslash s ∧
  ¬ hasAsciiControl s ∧
  ¬ hasEdgeAsciiWhitespace s ∧
  (allowTrailing = false → ¬ hasTrailingSlash s)

@[expose] def blindCliPathRecord : IntentRecord (Bool → String → Bool) where
  shape := .function Bool (fun _ => String → Bool)
  dom := []
  props := [
    { name := "rejectsEmpty", holds := fun w => ∀ allowTrailing, w allowTrailing "" = false },
    { name := "rejectsTraversal", holds := fun w => ∀ allowTrailing s, hasTraversalSegment s → w allowTrailing s = false },
    { name := "rejectsDoubleSlash", holds := fun w => ∀ allowTrailing s, hasDoubleSlash s → w allowTrailing s = false },
    { name := "rejectsBackslash", holds := fun w => ∀ allowTrailing s, hasBackslash s → w allowTrailing s = false },
    { name := "rejectsAsciiControl", holds := fun w => ∀ allowTrailing s, hasAsciiControl s → w allowTrailing s = false },
    { name := "rejectsEdgeWhitespace", holds := fun w => ∀ allowTrailing s, hasEdgeAsciiWhitespace s → w allowTrailing s = false },
    { name := "rejectsTrailingSlashWhenDisallowed", holds := fun w => ∀ s, hasTrailingSlash s → w false s = false },
    { name := "acceptsValid", holds := fun w => ∀ allowTrailing s, validCliPath allowTrailing s → w allowTrailing s = true }
  ]
  vocab := [
    { name := "hasTraversalSegment", Arg := String, holds := hasTraversalSegment },
    { name := "hasDoubleSlash", Arg := String, holds := hasDoubleSlash },
    { name := "hasBackslash", Arg := String, holds := hasBackslash },
    { name := "isAsciiControl", Arg := Char, holds := isAsciiControl },
    { name := "hasAsciiControl", Arg := String, holds := hasAsciiControl },
    { name := "isAsciiWhitespace", Arg := Char, holds := isAsciiWhitespace },
    { name := "hasEdgeAsciiWhitespace", Arg := String, holds := hasEdgeAsciiWhitespace },
    { name := "hasTrailingSlash", Arg := String, holds := hasTrailingSlash },
    { name := "validCliPath", Arg := Bool × String, holds := fun p => validCliPath p.1 p.2 }
  ]

end BlindCliPath

namespace BlindTlaIdent

@[expose] def maxTlaIdentLen : Nat := 128

@[expose] def isSafeTlaIdentChar (c : Char) : Prop :=
  ('A' ≤ c ∧ c ≤ 'Z') ∨
  ('a' ≤ c ∧ c ≤ 'z') ∨
  ('0' ≤ c ∧ c ≤ '9') ∨
  c = '_' ∨ c = '.' ∨ c = ':' ∨ c = '/' ∨ c = '@' ∨ c = '-'

@[expose] def isTlaStringHazard (c : Char) : Prop :=
  c = '"' ∨ c = '\\' ∨ c = '\n' ∨ c = '\r' ∨ c.toNat < 32 ∨ c.toNat = 127

@[expose] def withinMaxTlaIdentLen (s : String) : Prop :=
  s.toList.length ≤ maxTlaIdentLen

@[expose] def allSafeTlaIdentChars (s : String) : Prop :=
  ∀ c ∈ s.toList, isSafeTlaIdentChar c

@[expose] def noTlaStringHazards (s : String) : Prop :=
  ∀ c ∈ s.toList, ¬ isTlaStringHazard c

@[expose] def validTlaIdent (allowEmpty : Bool) (s : String) : Prop :=
  (s = "" → allowEmpty = true) ∧ withinMaxTlaIdentLen s ∧ allSafeTlaIdentChars s

@[expose] def blindTlaIdentRecord : IntentRecord (Bool → String → Bool) :=
  { shape := .function Bool (fun _ => String → Bool),
    dom := [],
    props :=
      [ { name := "empty_iff_allow_empty",
          holds := fun f => ∀ allowEmpty, f allowEmpty "" = allowEmpty },
        { name := "nonempty_independent_of_allow_empty",
          holds := fun f => ∀ s, s ≠ "" → f true s = f false s },
        { name := "bounded_length",
          holds := fun f => ∀ allowEmpty s, f allowEmpty s = true → withinMaxTlaIdentLen s },
        { name := "closed_safe_alphabet",
          holds := fun f => ∀ allowEmpty s, f allowEmpty s = true → allSafeTlaIdentChars s },
        { name := "no_tla_string_injection",
          holds := fun f => ∀ allowEmpty s, f allowEmpty s = true → noTlaStringHazards s },
        { name := "accepts_valid_ident",
          holds := fun f => ∀ allowEmpty s, validTlaIdent allowEmpty s → f allowEmpty s = true } ],
    vocab :=
      [ { name := "isSafeTlaIdentChar",
          Arg := Char,
          holds := isSafeTlaIdentChar },
        { name := "isTlaStringHazard",
          Arg := Char,
          holds := isTlaStringHazard },
        { name := "withinMaxTlaIdentLen",
          Arg := String,
          holds := withinMaxTlaIdentLen },
        { name := "allSafeTlaIdentChars",
          Arg := String,
          holds := allSafeTlaIdentChars },
        { name := "noTlaStringHazards",
          Arg := String,
          holds := noTlaStringHazards },
        { name := "validTlaIdent",
          Arg := Bool × String,
          holds := fun p => validTlaIdent p.1 p.2 } ] }

end BlindTlaIdent

namespace BlindOrdinalCompress

@[expose] def HasKey (s : String) (out : List (String × Nat)) : Prop :=
  ∃ n, (s, n) ∈ out

@[expose] def KeysStrictlyAscending (out : List (String × Nat)) : Prop :=
  ∀ (i j : Nat) (hi : i < out.length) (hj : j < out.length),
    i < j → (out[i]'hi).1 < (out[j]'hj).1

@[expose] def ContiguousOrdinals (out : List (String × Nat)) : Prop :=
  ∀ (i : Nat) (h : i < out.length), (out[i]'h).2 = i + 1

@[expose] def OrderPreserving (out : List (String × Nat)) : Prop :=
  ∀ (p q : String × Nat), p ∈ out → q ∈ out → (p.1 < q.1 ↔ p.2 < q.2)

@[expose] def SameElements (xs ys : List String) : Prop :=
  ∀ s, s ∈ xs ↔ s ∈ ys

@[expose] def blindOrdinalCompressRecord :
    IntentRecord (List String → List (String × Nat)) :=
  { shape := .function _ _,
    dom := [],
    props :=
      [ { name := "keys_complete",
          holds := fun f => ∀ xs s, s ∈ xs → HasKey s (f xs) },
        { name := "keys_sound",
          holds := fun f => ∀ xs s, HasKey s (f xs) → s ∈ xs },
        { name := "keys_strictly_ascending",
          holds := fun f => ∀ xs, KeysStrictlyAscending (f xs) },
        { name := "ordinals_contiguous_one_based",
          holds := fun f => ∀ xs, ContiguousOrdinals (f xs) },
        { name := "strict_order_preserving",
          holds := fun f => ∀ xs, OrderPreserving (f xs) },
        { name := "order_and_duplicate_invariant",
          holds := fun f => ∀ xs ys, SameElements xs ys → f xs = f ys } ],
    vocab :=
      [ { name := "HasKey",
          Arg := String × List (String × Nat),
          holds := fun p => HasKey p.1 p.2 },
        { name := "KeysStrictlyAscending",
          Arg := List (String × Nat),
          holds := KeysStrictlyAscending },
        { name := "ContiguousOrdinals",
          Arg := List (String × Nat),
          holds := ContiguousOrdinals },
        { name := "OrderPreserving",
          Arg := List (String × Nat),
          holds := OrderPreserving },
        { name := "SameElements",
          Arg := List String × List String,
          holds := fun p => SameElements p.1 p.2 } ] }

end BlindOrdinalCompress

namespace BlindTickCompress

@[expose] def StrictlyAscending (xs : List Nat) : Prop :=
  List.Pairwise (· < ·) xs

@[expose] def ContiguousOneBased (ids : List Nat) : Prop :=
  ids = (List.range ids.length).map (fun n => n + 1)

@[expose] def OrderPreserving (pairs : List (Nat × Nat)) : Prop :=
  ∀ t1 o1 t2 o2, (t1, o1) ∈ pairs → (t2, o2) ∈ pairs → (t1 < t2 ↔ o1 < o2)

@[expose] def SameTickSet (p : List Nat × List Nat) : Prop :=
  ∀ t, t ∈ p.1 ↔ t ∈ p.2

@[expose] def blindTickCompressRecord : IntentRecord (List Nat → List (Nat × Nat)) where
  shape := .function (List Nat) (fun _ => List (Nat × Nat))
  dom := []
  props := [
    { name := "keys_complete"
      holds := fun f => ∀ xs t, t ∈ xs → ∃ ord, (t, ord) ∈ f xs },
    { name := "keys_sound"
      holds := fun f => ∀ xs t ord, (t, ord) ∈ f xs → t ∈ xs },
    { name := "keys_strictly_ascending"
      holds := fun f => ∀ xs, StrictlyAscending ((f xs).map Prod.fst) },
    { name := "ids_contiguous_one_based"
      holds := fun f => ∀ xs, ContiguousOneBased ((f xs).map Prod.snd) },
    { name := "preserves_strict_order"
      holds := fun f => ∀ xs, OrderPreserving (f xs) },
    { name := "set_extensional"
      holds := fun f => ∀ xs ys, SameTickSet (xs, ys) → f xs = f ys }
  ]
  vocab := [
    { name := "StrictlyAscending"
      Arg := List Nat
      holds := StrictlyAscending },
    { name := "ContiguousOneBased"
      Arg := List Nat
      holds := ContiguousOneBased },
    { name := "OrderPreserving"
      Arg := List (Nat × Nat)
      holds := OrderPreserving },
    { name := "SameTickSet"
      Arg := List Nat × List Nat
      holds := SameTickSet }
  ]

end BlindTickCompress

namespace BlindAssumedVersion

@[expose] def ticksPerMs : Nat := 10000

@[expose] def exactMatch (val ticks : Nat) (del : Bool) : Nat × Nat × Bool × Nat → Prop
  | (v, t, d, _) => v = val ∧ t = ticks ∧ d = del

@[expose] def msAligned (ticks : Nat) : Prop :=
  ticks % ticksPerMs = 0

@[expose] def msMatch (val ticks : Nat) (del : Bool) : Nat × Nat × Bool × Nat → Prop
  | (v, t, d, _) => v = val ∧ t / ticksPerMs = ticks / ticksPerMs ∧ d = del

@[expose] def isLatestMatch
    (p : Nat × Nat × Bool × Nat → Prop)
    (history : List (Nat × Nat × Bool × Nat))
    (ver : Nat) : Prop :=
  ∃ (pre post : List (Nat × Nat × Bool × Nat)) (v t : Nat) (d : Bool),
    history = pre ++ ((v, t, d, ver) :: post) ∧
    p (v, t, d, ver) ∧
    ∀ e ∈ post, ¬ p e

@[expose] def blindAssumedVersionRecord :
    LeanIntent.IntentRecord (List (Nat × Nat × Bool × Nat) → Nat → Nat → Bool → Nat → Nat) where
  shape := .function _ _
  dom := []
  props :=
    [ { name := "exact_match_returns_most_recent"
        holds := fun f =>
          ∀ (history : List (Nat × Nat × Bool × Nat)) (val ticks : Nat) (del : Bool)
            (mismatchVer ver : Nat),
            isLatestMatch (exactMatch val ticks del) history ver →
            f history val ticks del mismatchVer = ver }
    , { name := "ms_fallback_returns_most_recent"
        holds := fun f =>
          ∀ (history : List (Nat × Nat × Bool × Nat)) (val ticks : Nat) (del : Bool)
            (mismatchVer ver : Nat),
            (∀ e ∈ history, ¬ exactMatch val ticks del e) →
            msAligned ticks →
            isLatestMatch (msMatch val ticks del) history ver →
            f history val ticks del mismatchVer = ver }
    , { name := "unaligned_ticks_forbid_ms_fallback"
        holds := fun f =>
          ∀ (history : List (Nat × Nat × Bool × Nat)) (val ticks : Nat) (del : Bool)
            (mismatchVer : Nat),
            (∀ e ∈ history, ¬ exactMatch val ticks del e) →
            ¬ msAligned ticks →
            f history val ticks del mismatchVer = mismatchVer }
    , { name := "no_match_returns_mismatch"
        holds := fun f =>
          ∀ (history : List (Nat × Nat × Bool × Nat)) (val ticks : Nat) (del : Bool)
            (mismatchVer : Nat),
            (∀ e ∈ history, ¬ exactMatch val ticks del e) →
            (∀ e ∈ history, ¬ msMatch val ticks del e) →
            f history val ticks del mismatchVer = mismatchVer }
    ]
  vocab :=
    [ { name := "exactMatch"
        Arg := Nat × Nat × Bool × (Nat × Nat × Bool × Nat)
        holds := fun (val, ticks, del, e) => exactMatch val ticks del e }
    , { name := "msAligned"
        Arg := Nat
        holds := msAligned }
    , { name := "msMatch"
        Arg := Nat × Nat × Bool × (Nat × Nat × Bool × Nat)
        holds := fun (val, ticks, del, e) => msMatch val ticks del e }
    , { name := "latestExactMatch"
        Arg := List (Nat × Nat × Bool × Nat) × Nat × Nat × Bool × Nat
        holds := fun (history, val, ticks, del, ver) =>
          isLatestMatch (exactMatch val ticks del) history ver }
    , { name := "latestMsMatch"
        Arg := List (Nat × Nat × Bool × Nat) × Nat × Nat × Bool × Nat
        holds := fun (history, val, ticks, del, ver) =>
          isLatestMatch (msMatch val ticks del) history ver }
    ]

end BlindAssumedVersion

namespace BlindTlcOutcome

@[expose] def passSentinel : String :=
  "Model checking completed. No error has been found."

@[expose] def deadlockSentinel : String :=
  "Error: Deadlock reached."

@[expose] def temporalSentinel : String :=
  "Error: Temporal properties were violated."

@[expose] def invariantSentinel (inv : String) : String :=
  "Error: Invariant " ++ inv ++ " is violated."

@[expose] def protocolInvariants : List String :=
  [ "TraceTypeOK"
  , "NoUnauthorizedDisclosure"
  , "NoPartialBatchWrite"
  , "NoLostCommittedUpdate"
  , "CheckpointMonotonicity"
  , "NoSkippedDocumentAcrossTies"
  ]

@[expose] def isProtocolInvariant (name : String) : Prop :=
  name ∈ protocolInvariants

@[expose] def isKnownFailure (tag : String) : Prop :=
  tag = "Deadlock" ∨ tag = "TraceReachedEnd" ∨ isProtocolInvariant tag

@[expose] def containsSubstr (haystack needle : String) : Prop :=
  ∃ pre suf : String, haystack = pre ++ needle ++ suf

@[expose] def blindTlcOutcomeRecord :
    LeanIntent.IntentRecord (Option String → Int → String → Bool) where
  shape := .function _ _
  dom := []
  props :=
    [ { name := "expected_pass"
        holds := fun w =>
          ∀ (code : Int) (out : String),
            w none code out = true ↔
              code = 0 ∧ containsSubstr out passSentinel }
    , { name := "expected_deadlock"
        holds := fun w =>
          ∀ (code : Int) (out : String),
            w (some "Deadlock") code out = true ↔
              code = 11 ∧ containsSubstr out deadlockSentinel }
    , { name := "expected_temporal_violation"
        holds := fun w =>
          ∀ (code : Int) (out : String),
            w (some "TraceReachedEnd") code out = true ↔
              code = 13 ∧ containsSubstr out temporalSentinel }
    , { name := "expected_invariant_violation"
        holds := fun w =>
          ∀ (inv : String) (code : Int) (out : String),
            isProtocolInvariant inv →
              (w (some inv) code out = true ↔
                code = 12 ∧ containsSubstr out (invariantSentinel inv)) }
    , { name := "reject_unknown_failure_expectation"
        holds := fun w =>
          ∀ (tag : String) (code : Int) (out : String),
            ¬ isKnownFailure tag →
              w (some tag) code out = false }
    ]
  vocab :=
    [ { name := "containsSubstr"
        Arg := String × String
        holds := fun (p : String × String) => containsSubstr p.1 p.2 }
    , { name := "isProtocolInvariant"
        Arg := String
        holds := isProtocolInvariant }
    , { name := "isKnownFailure"
        Arg := String
        holds := isKnownFailure }
    ]

end BlindTlcOutcome

end RxDBVerifySpecification.BlindSecondModel
