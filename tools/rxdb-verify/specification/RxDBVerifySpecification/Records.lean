module

public import LeanIntent.Record
public import RxDBVerifySpecification.Spec

public section

namespace RxDBVerifySpecification.Records

open LeanIntent RxDBVerifySpecification.Healthy RxDBVerifySpecification.Spec

@[expose] def iso8601Record : IntentRecord (String → Option Nat) where
  shape := .function _ _
  dom := []
  props :=
    [ ⟨"parses exact 7-digit 100ns UTC ticks iff input is a valid in-range ISO-8601 timestamp"
      , fun f => ∀ s, Iso8601Spec s (f s)⟩
    ]
  vocab :=
    [ ⟨"Iso8601Spec", String × Option Nat, fun p => Iso8601Spec p.1 p.2⟩
    ]

@[expose] def cliPathRecord : IntentRecord (Bool → String → Bool) where
  shape := .function _ _
  dom := []
  props :=
    [ ⟨"accepts a CLI or environment path iff it is canonical with no traversal, control chars, or backslashes"
      , fun f => ∀ allowTrailing s, CliPathSpec allowTrailing s (f allowTrailing s)⟩
    ]
  vocab :=
    [ ⟨"CliPathSpec", Bool × String × Bool, fun p => CliPathSpec p.1 p.2.1 p.2.2⟩
    ]

@[expose] def tlaIdentRecord : IntentRecord (Bool → String → Bool) where
  shape := .function _ _
  dom := []
  props :=
    [ ⟨"accepts a TLA+ identifier string iff it uses closed safe ASCII characters within 128 bytes"
      , fun f => ∀ allowEmpty s, TlaIdentSpec allowEmpty s (f allowEmpty s)⟩
    ]
  vocab :=
    [ ⟨"TlaIdentSpec", Bool × String × Bool, fun p => TlaIdentSpec p.1 p.2.1 p.2.2⟩
    ]

@[expose] def ordinalCompressRecord : IntentRecord (List String → List (String × Nat)) where
  shape := .function _ _
  dom := []
  props :=
    [ ⟨"keys are strictly ascending in ordinal string order"
      , fun f => ∀ xs, KeysSortedStr (f xs)⟩
    , ⟨"preserves the exact set of distinct input keys"
      , fun f => ∀ xs, ExactKeysStr xs (f xs)⟩
    , ⟨"assigns contiguous 1-based identifiers"
      , fun f => ∀ xs, ContiguousIdsStr (f xs)⟩
    ]
  vocab :=
    [ ⟨"KeysSortedStr", List (String × Nat), KeysSortedStr⟩
    , ⟨"ExactKeysStr", List String × List (String × Nat), fun p => ExactKeysStr p.1 p.2⟩
    , ⟨"ContiguousIdsStr", List (String × Nat), ContiguousIdsStr⟩
    ]

@[expose] def tickCompressRecord : IntentRecord (List Nat → List (Nat × Nat)) where
  shape := .function _ _
  dom := []
  props :=
    [ ⟨"keys are strictly ascending in numeric tick order"
      , fun f => ∀ xs, KeysSortedNat (f xs)⟩
    , ⟨"preserves the exact set of distinct input ticks"
      , fun f => ∀ xs, ExactKeysNat xs (f xs)⟩
    , ⟨"assigns contiguous 1-based identifiers"
      , fun f => ∀ xs, ContiguousIdsNat (f xs)⟩
    ]
  vocab :=
    [ ⟨"KeysSortedNat", List (Nat × Nat), KeysSortedNat⟩
    , ⟨"ExactKeysNat", List Nat × List (Nat × Nat), fun p => ExactKeysNat p.1 p.2⟩
    , ⟨"ContiguousIdsNat", List (Nat × Nat), ContiguousIdsNat⟩
    ]

@[expose] def assumedVersionRecord :
    IntentRecord (List (Nat × Nat × Bool × Nat) → Nat → Nat → Bool → Nat → Nat) where
  shape := .function _ _
  dom := []
  props :=
    [ ⟨"resolves exact 7-digit tick matches first, falls back to ms-aligned buckets only when ticks mod 10000 = 0, else mismatchVer"
      , fun f => ∀ h v t d m, AssumedVersionSpec h v t d m (f h v t d m)⟩
    ]
  vocab :=
    [ ⟨"AssumedVersionSpec"
      , List (Nat × Nat × Bool × Nat) × Nat × Nat × Bool × Nat × Nat
      , fun p => AssumedVersionSpec p.1 p.2.1 p.2.2.1 p.2.2.2.1 p.2.2.2.2.1 p.2.2.2.2.2⟩
    ]

@[expose] def tlcOutcomeRecord : IntentRecord (Option String → Int → String → Bool) where
  shape := .function _ _
  dom := []
  props :=
    [ ⟨"accepts a TLC run iff exit code and output match the exact expected pass or failure predicate"
      , fun f => ∀ exp rc out, TlcOutcomeSpec exp rc out (f exp rc out)⟩
    ]
  vocab :=
    [ ⟨"TlcOutcomeSpec"
      , Option String × Int × String × Bool
      , fun p => TlcOutcomeSpec p.1 p.2.1 p.2.2.1 p.2.2.2⟩
    ]

end RxDBVerifySpecification.Records
