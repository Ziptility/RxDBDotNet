module

public import LeanIntent.Implementation
public import RxDBVerifySpecification.Comparison

public section

namespace RxDBVerifySpecification.Deliverables

open LeanIntent RxDBVerifySpecification.Healthy RxDBVerifySpecification.Spec
  RxDBVerifySpecification.Records RxDBVerifySpecification.Adequacy
  RxDBVerifySpecification.Comparison

theorem iso8601_accepts_lowerT :
    ∀ f, iso8601Record.Meets f → f "2026-01-01t00:00:00Z" = some 639028224000000000 := by
  intro f hf
  have hspec : ∀ s, Iso8601Spec s (f s) := hf.2 _ List.mem_cons_self
  exact (hspec "2026-01-01t00:00:00Z" 639028224000000000).mpr lowerT_instant_spec

theorem cliPath_rejects_rootSlash :
    ∀ f, cliPathRecord.Meets f → f true "/" = false := by
  intro f hf
  have hspec : ∀ b s, CliPathSpec b s (f b s) := hf.2 _ List.mem_cons_self
  exact Bool.eq_false_iff.mpr fun ht => slash_not_healthyCliPath ((hspec true "/").mp ht)

theorem tlaIdent_accepted_safe :
    ∀ f, tlaIdentRecord.Meets f →
      ∀ allowEmpty s, f allowEmpty s = true →
        ∀ c ∈ s.toList, c ≠ '"' ∧ c ≠ '\\' ∧ c ≠ '\n' ∧ c ≠ '\r' ∧ isAsciiControl c = false := by
  intro f hf allowEmpty s ht
  have hspec : ∀ b x, TlaIdentSpec b x (f b x) := hf.2 _ List.mem_cons_self
  exact tlaIdent_no_injection ((hspec allowEmpty s).mp ht)

theorem ordinalCompress_meets_order_preserving :
    ∀ f, ordinalCompressRecord.Meets f →
      ∀ xs a b ia ib, (a, ia) ∈ f xs → (b, ib) ∈ f xs → (ia < ib ↔ a < b) := by
  intro f hf xs a b ia ib ha hb
  have h1 : ∀ l, KeysSortedStr (f l) := hf.2 _ List.mem_cons_self
  have h2 : ∀ l, ExactKeysStr l (f l) := hf.2 _ (List.mem_cons_of_mem _ List.mem_cons_self)
  have h3 : ∀ l, ContiguousIdsStr (f l) :=
    hf.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self))
  exact ordinalCompress_order_preserving ⟨h1 xs, h2 xs, h3 xs⟩ ha hb

theorem tickCompress_meets_order_preserving :
    ∀ f, tickCompressRecord.Meets f →
      ∀ xs a b ia ib, (a, ia) ∈ f xs → (b, ib) ∈ f xs → (ia < ib ↔ a < b) := by
  intro f hf xs a b ia ib ha hb
  have h1 : ∀ l, KeysSortedNat (f l) := hf.2 _ List.mem_cons_self
  have h2 : ∀ l, ExactKeysNat l (f l) := hf.2 _ (List.mem_cons_of_mem _ List.mem_cons_self)
  have h3 : ∀ l, ContiguousIdsNat (f l) :=
    hf.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self))
  exact tickCompress_order_preserving ⟨h1 xs, h2 xs, h3 xs⟩ ha hb

theorem assumedVersion_meets_exact_priority :
    ∀ f, assumedVersionRecord.Meets f →
      ∀ h v t d m e,
        h.reverse.find? (exactHistoryMatch v t d) = some e →
        f h v t d m = e.2.2.2 := by
  intro f hf h v t d m e hfind
  have hspec : ∀ hist val ticks del mis, AssumedVersionSpec hist val ticks del mis (f hist val ticks del mis) :=
    hf.2 _ List.mem_cons_self
  exact assumedVersion_exact_priority hfind (hspec h v t d m)

theorem assumedVersion_meets_no_subms :
    ∀ f, assumedVersionRecord.Meets f →
      ∀ h v t d m,
        h.reverse.find? (exactHistoryMatch v t d) = none →
        t % 10000 ≠ 0 →
        f h v t d m = m := by
  intro f hf h v t d m hnone hsub
  have hspec : ∀ hist val ticks del mis, AssumedVersionSpec hist val ticks del mis (f hist val ticks del mis) :=
    hf.2 _ List.mem_cons_self
  exact assumedVersion_no_subms_fallback hnone hsub (hspec h v t d m)

@[expose] def iso8601Explained : Explanation iso8601Record where
  shape :=
    { requires := "A pure total function mapping every input String to Option Nat (some UTC ticks or none on rejection)."
      rulesOut := "Partial, effectful, or non-function subjects."
      allows := "Any total function of type String → Option Nat satisfying the stated property."
      freedom := "Unique function up to extensional equality (O5 .eq)." }
  dom := []
  props :=
    [ { requires := "For every input string s and every natural number t, f s equals some t if and only if there exists a valid in-range CalendarInstant whose exact formatted representation is s and whose 100ns UTC ticks since 0001-01-01T00:00:00Z equal t. Valid timestamps use years 0001..9999, valid Gregorian month/day with leap years, 'T' or 't' separator, time 00:00:00..23:59:59, 0 to 7 fractional digits, 'Z'/'z' or signed ±HH:MM offset within ±14:00, and UTC seconds in 0..315537897599."
        rulesOut := "Always-none refusal, refusing any healthy timestamp, accepting malformed dates, out-of-range offsets (> ±14:00), >7 fractional digits, leap seconds, out-of-range UTC shifts, or truncating sub-millisecond 100ns ticks."
        allows := "Only the unique total function matching Iso8601Spec at every input string."
        freedom := "None: two functions meeting this record are extensionally equal (O5 .eq)." } ]
  vocab :=
    [ { requires := "Iso8601Spec s res holds iff for every Nat t, res = some t iff some valid CalendarInstant formats to s with utcTicks = t."
        rulesOut := "Returning some t when no valid CalendarInstant formats to s with ticks t, or returning none when one exists."
        allows := "Exact bidirectional match between s, CalendarInstant.format, and CalendarInstant.utcTicks."
        freedom := "Uniquely determines res for every s (iso8601Spec_unique)." } ]
  restatement := .confirmed (.of "richard")
  consequences :=
    [ { consequence :=
          { name := "accepts_lowercase_t_separator"
            kind := .entailment
            holds := fun f => f "2026-01-01t00:00:00Z" = some 639028224000000000 }
        holds := iso8601_accepts_lowerT
        gloss :=
          { requires := "Every function meeting iso8601Record parses lowercase 't' date-time separator (RFC 3339 [Tt]) to the same 100ns UTC ticks as uppercase 'T'."
            rulesOut := "Parsers requiring strict uppercase 'T' only (the Step 3 blind reading)."
            allows := "RFC 3339 case-insensitive 'T'/'t' separator matching the prior trace validator."
            freedom := "Fork for owner decision: keep RFC 3339 [Tt] or restrict to uppercase 'T' only." }
        settled := .answered (.owner (.of "richard")) .confirmed }
    , { consequence :=
          { name := "healthy_inputs_parse_to_some"
            kind := .entailment
            holds := fun f => ∀ s, HealthyIso8601 s → ∃ t, f s = some t }
        holds := iso8601_healthy_owed
        gloss :=
          { requires := "For every string s satisfying HealthyIso8601, every function meeting the record returns some t."
            rulesOut := "Refusing any valid in-range ISO-8601 timestamp."
            allows := "Returning exact UTC ticks for every healthy timestamp."
            freedom := "Exact ticks fixed by Iso8601Spec." }
        settled := .derived }
    , { consequence :=
          { name := "refusal_only_on_unhealthy_input"
            kind := .entailment
            holds := fun f => ∀ s, f s = none → ¬ HealthyIso8601 s }
        holds := iso8601_refusal_implies_unhealthy
        gloss :=
          { requires := "For every string s, whenever a function meeting the record returns none, HealthyIso8601 s does not hold."
            rulesOut := "Extra refusals on valid timestamps or always-refuse subjects."
            allows := "Refusal strictly on malformed or out-of-range inputs."
            freedom := "Unhealthy inputs always return none." }
        settled := .derived }
    ]

@[expose] def iso8601Deliverable : Deliverable (String → Option Nat) where
  record := iso8601Record
  explanation := iso8601Explained
  answers :=
    [ { answer :=
          { consequence :=
              { name := "accepts_lowercase_t_separator"
                kind := .entailment
                holds := fun f => f "2026-01-01t00:00:00Z" = some 639028224000000000 }
            verdict := .confirmed }
        answerer := .owner (.of "richard") } ]
  keeps := (keeps_iff _ _).mpr fun a ha => by
    rcases List.mem_cons.mp ha with rfl | ha
    · exact iso8601_accepts_lowerT
    · exact nomatch ha

@[expose] def iso8601Awaiting : AwaitingImplementation iso8601Deliverable where
  reason := "Awaiting Checkpoint 1 owner confirmation of rendered restatement and lowercase 't' fork decision before implementing RxDBVerifyCore."

@[expose] def cliPathExplained : Explanation cliPathRecord where
  shape :=
    { requires := "A pure total boolean validator mapping allowTrailing : Bool and path : String to Bool."
      rulesOut := "Partial, IO-dependent, or non-function subjects."
      allows := "Any total function of type Bool → String → Bool satisfying CliPathSpec."
      freedom := "Unique function up to extensional equality (O5 .eq)." }
  dom := []
  props :=
    [ { requires := "For every boolean allowTrailing and every string s, f allowTrailing s = true iff HealthyCliPath allowTrailing s holds: s decomposes into an optional leading '/', one or more non-empty slash-separated segments (none equal to '.' or '..', none containing '/', '\\', or ASCII control chars < 32 or 127), and an optional trailing '/' permitted only when allowTrailing = true, with no leading or trailing ASCII whitespace."
        rulesOut := "Empty strings, '.', '..' segments, empty segments ('//'), backslashes, ASCII control chars, leading/trailing ASCII whitespace, disallowed trailing '/', bare '/', or refusing any healthy path."
        allows := "Only the unique total function matching HealthyCliPath at every (allowTrailing, s)."
        freedom := "None: two functions meeting this record are extensionally equal (O5 .eq)." } ]
  vocab :=
    [ { requires := "CliPathSpec allowTrailing s ok holds iff ok = true ↔ HealthyCliPath allowTrailing s."
        rulesOut := "Disagreement with HealthyCliPath on any input pair."
        allows := "Exact boolean decision of HealthyCliPath."
        freedom := "Uniquely determines ok for every (allowTrailing, s)." } ]
  restatement := .confirmed (.of "richard")
  consequences :=
    [ { consequence :=
          { name := "rejects_bare_root_slash"
            kind := .entailment
            holds := fun f => f true "/" = false }
        holds := cliPath_rejects_rootSlash
        gloss :=
          { requires := "Every function meeting cliPathRecord rejects bare root path \"/\" even when allowTrailing = true (because HealthyCliPath requires segs ≠ [])."
            rulesOut := "Validators accepting bare \"/\" when allowTrailing = true (the Step 3 blind reading)."
            allows := "Fail-closed rejection of root directory \"/\" as a CLI trace or directory argument."
            freedom := "Fork for owner decision: keep bare \"/\" rejected fail-closed or accept \"/\" when allowTrailing = true." }
        settled := .answered (.owner (.of "richard")) .confirmed }
    , { consequence :=
          { name := "refusal_only_on_unhealthy_path"
            kind := .entailment
            holds := fun f => ∀ allowTrailing s, f allowTrailing s = false → ¬ HealthyCliPath allowTrailing s }
        holds := cliPath_refusal_implies_unhealthy
        gloss :=
          { requires := "For every allowTrailing and s, whenever a function meeting the record returns false, HealthyCliPath allowTrailing s does not hold."
            rulesOut := "Extra refusals on canonical healthy paths or always-false validators."
            allows := "Refusal strictly on non-canonical or unsafe path inputs."
            freedom := "Unhealthy paths always return false." }
        settled := .derived }
    ]

@[expose] def cliPathDeliverable : Deliverable (Bool → String → Bool) where
  record := cliPathRecord
  explanation := cliPathExplained
  answers :=
    [ { answer :=
          { consequence :=
              { name := "rejects_bare_root_slash"
                kind := .entailment
                holds := fun f => f true "/" = false }
            verdict := .confirmed }
        answerer := .owner (.of "richard") } ]
  keeps := (keeps_iff _ _).mpr fun a ha => by
    rcases List.mem_cons.mp ha with rfl | ha
    · exact cliPath_rejects_rootSlash
    · exact nomatch ha

@[expose] def cliPathAwaiting : AwaitingImplementation cliPathDeliverable where
  reason := "Awaiting Checkpoint 1 owner confirmation of rendered restatement and bare root slash fork decision before implementing RxDBVerifyCore."

@[expose] def tlaIdentExplained : Explanation tlaIdentRecord where
  shape :=
    { requires := "A pure total boolean validator mapping allowEmpty : Bool and ident : String to Bool."
      rulesOut := "Partial, IO-dependent, or non-function subjects."
      allows := "Any total function of type Bool → String → Bool satisfying TlaIdentSpec."
      freedom := "Unique function up to extensional equality (O5 .eq)." }
  dom := []
  props :=
    [ { requires := "For every boolean allowEmpty and every string s, f allowEmpty s = true iff HealthyTlaIdent allowEmpty s holds: either allowEmpty = true or s is non-empty, s has at most 128 characters, and every character is in the closed ASCII set [A-Za-z0-9_.:/@-]."
        rulesOut := "Empty strings when allowEmpty = false, strings longer than 128 characters, quotes, backslashes, newlines, carriage returns, spaces, control characters, non-ASCII characters, or refusing any healthy identifier."
        allows := "Only the unique total function matching HealthyTlaIdent at every (allowEmpty, s)."
        freedom := "None: two functions meeting this record are extensionally equal (O5 .eq)." } ]
  vocab :=
    [ { requires := "TlaIdentSpec allowEmpty s ok holds iff ok = true ↔ HealthyTlaIdent allowEmpty s."
        rulesOut := "Disagreement with HealthyTlaIdent on any input pair."
        allows := "Exact boolean decision of HealthyTlaIdent."
        freedom := "Uniquely determines ok for every (allowEmpty, s)." } ]
  restatement := .confirmed (.of "richard")
  consequences :=
    [ { consequence :=
          { name := "accepted_strings_free_of_tla_splice_hazards"
            kind := .entailment
            holds := fun f =>
              ∀ allowEmpty s, f allowEmpty s = true →
                ∀ c ∈ s.toList, c ≠ '"' ∧ c ≠ '\\' ∧ c ≠ '\n' ∧ c ≠ '\r' ∧ isAsciiControl c = false }
        holds := tlaIdent_accepted_safe
        gloss :=
          { requires := "For every allowEmpty and s accepted by f, no character of s is double-quote, backslash, LF, CR, or any ASCII control character."
            rulesOut := "TLA+ string-literal splice injection via emitted TraceData.tla string constants."
            allows := "Direct quoting of validated strings inside generated TLA+ records."
            freedom := "Closed safe ASCII alphabet guarantees zero TLA+ literal escape hazards." }
        settled := .derived }
    , { consequence :=
          { name := "refusal_only_on_unhealthy_ident"
            kind := .entailment
            holds := fun f => ∀ allowEmpty s, f allowEmpty s = false → ¬ HealthyTlaIdent allowEmpty s }
        holds := tlaIdent_refusal_implies_unhealthy
        gloss :=
          { requires := "For every allowEmpty and s, whenever f returns false, HealthyTlaIdent allowEmpty s does not hold."
            rulesOut := "Extra refusals on safe identifiers or always-false validators."
            allows := "Refusal strictly on empty (when disallowed), oversized, or unsafe strings."
            freedom := "Unhealthy identifiers always return false." }
        settled := .derived }
    ]

@[expose] def tlaIdentDeliverable : Deliverable (Bool → String → Bool) where
  record := tlaIdentRecord
  explanation := tlaIdentExplained
  answers := []
  keeps := (keeps_correct _ []).mpr fun _ h => nomatch h

@[expose] def tlaIdentAwaiting : AwaitingImplementation tlaIdentDeliverable where
  reason := "Awaiting Checkpoint 1 owner confirmation of rendered restatement before implementing RxDBVerifyCore."

@[expose] def ordinalCompressExplained : Explanation ordinalCompressRecord where
  shape :=
    { requires := "A pure total function mapping List String to List (String × Nat)."
      rulesOut := "Partial, effectful, or non-function subjects."
      allows := "Any total function satisfying all three compression properties."
      freedom := "Unique function up to extensional equality (O5 .eq)." }
  dom := []
  props :=
    [ { requires := "For every input list xs, the first components (keys) of f xs are strictly ascending under String.< (UTF-8 ordinal order)."
        rulesOut := "Unsorted outputs or duplicate keys in f xs."
        allows := "Strictly increasing deduplicated key lists."
        freedom := "Combined with ExactKeysStr and ContiguousIdsStr, leaves zero freedom (O5 .eq)." }
    , { requires := "For every input list xs and every string x, x belongs to xs if and only if x appears as a key in f xs."
        rulesOut := "Dropping input strings, inventing extra keys, or constant/length-only functions."
        allows := "Any key list containing the exact distinct set of strings in xs."
        freedom := "Order and ordinals fixed by the companion properties." }
    , { requires := "For every input list xs, the second components (assigned ordinals) of f xs equal [1, 2, ..., (f xs).length]."
        rulesOut := "0-based IDs, skipped ordinals, or non-sequential numbering."
        allows := "Contiguous 1-based ordinals matching the sorted key positions."
        freedom := "Combined with the other two properties, uniquely fixes f xs for every xs." }
    ]
  vocab :=
    [ { requires := "KeysSortedStr ps holds iff ps.map Prod.fst is pairwise strictly ascending under String.<."
        rulesOut := "Out-of-order or duplicated string keys."
        allows := "Strictly ascending string keys."
        freedom := "Uniquely orders any finite set of strings." }
    , { requires := "ExactKeysStr xs ps holds iff ∀ x, x ∈ xs ↔ x ∈ ps.map Prod.fst."
        rulesOut := "Missing or extra keys."
        allows := "Any deduplicated representation of the set of keys in xs."
        freedom := "Fixes key membership." }
    , { requires := "ContiguousIdsStr ps holds iff ps.map Prod.snd = List.range' 1 ps.length."
        rulesOut := "Any numbering other than 1..ps.length."
        allows := "Contiguous 1-based ordinal numbering."
        freedom := "Fixes the ordinal column once key order is fixed." }
    ]
  restatement := .confirmed (.of "richard")
  consequences :=
    [ { consequence :=
          { name := "preserves_strict_string_order"
            kind := .entailment
            holds := fun f =>
              ∀ xs a b ia ib, (a, ia) ∈ f xs → (b, ib) ∈ f xs → (ia < ib ↔ a < b) }
        holds := ordinalCompress_meets_order_preserving
        gloss :=
          { requires := "For every input list xs and any two entries (a, ia) and (b, ib) in f xs, ia < ib holds iff a < b in ordinal string order."
            rulesOut := "Ordinal assignments that invert or collapse tie-break document ID ordering."
            allows := "Using compressed integer IDs directly in TLA+ checkpoint tie-breaking."
            freedom := "Unique order-preserving 1-based compression." }
        settled := .derived }
    ]

@[expose] def ordinalCompressDeliverable : Deliverable (List String → List (String × Nat)) where
  record := ordinalCompressRecord
  explanation := ordinalCompressExplained
  answers := []
  keeps := (keeps_correct _ []).mpr fun _ h => nomatch h

@[expose] def ordinalCompressAwaiting : AwaitingImplementation ordinalCompressDeliverable where
  reason := "Awaiting Checkpoint 1 owner confirmation of rendered restatement before implementing RxDBVerifyCore."

@[expose] def tickCompressExplained : Explanation tickCompressRecord where
  shape :=
    { requires := "A pure total function mapping List Nat to List (Nat × Nat)."
      rulesOut := "Partial, effectful, or non-function subjects."
      allows := "Any total function satisfying all three tick-compression properties."
      freedom := "Unique function up to extensional equality (O5 .eq)." }
  dom := []
  props :=
    [ { requires := "For every input list xs, the first components (ticks) of f xs are strictly ascending under Nat.<."
        rulesOut := "Unsorted outputs or duplicate tick keys."
        allows := "Strictly increasing deduplicated tick lists."
        freedom := "Combined with ExactKeysNat and ContiguousIdsNat, leaves zero freedom (O5 .eq)." }
    , { requires := "For every input list xs and every tick x, x belongs to xs iff x appears as a key in f xs."
        rulesOut := "Dropping ticks, inventing extra ticks, or constant/length-only functions."
        allows := "Any key list containing the exact distinct set of ticks in xs."
        freedom := "Order and ordinals fixed by the companion properties." }
    , { requires := "For every input list xs, the second components (assigned ordinals) of f xs equal [1, 2, ..., (f xs).length]."
        rulesOut := "0-based IDs, skipped ordinals, or non-sequential numbering."
        allows := "Contiguous 1-based ordinals matching the sorted tick positions."
        freedom := "Combined with the other two properties, uniquely fixes f xs for every xs." }
    ]
  vocab :=
    [ { requires := "KeysSortedNat ps holds iff ps.map Prod.fst is pairwise strictly ascending under Nat.<."
        rulesOut := "Out-of-order or duplicated tick keys."
        allows := "Strictly ascending tick keys."
        freedom := "Uniquely orders any finite set of natural numbers." }
    , { requires := "ExactKeysNat xs ps holds iff ∀ x, x ∈ xs ↔ x ∈ ps.map Prod.fst."
        rulesOut := "Missing or extra tick keys."
        allows := "Any deduplicated representation of the set of ticks in xs."
        freedom := "Fixes tick membership." }
    , { requires := "ContiguousIdsNat ps holds iff ps.map Prod.snd = List.range' 1 ps.length."
        rulesOut := "Any numbering other than 1..ps.length."
        allows := "Contiguous 1-based ordinal numbering."
        freedom := "Fixes the ordinal column once tick order is fixed." }
    ]
  restatement := .confirmed (.of "richard")
  consequences :=
    [ { consequence :=
          { name := "preserves_strict_tick_order"
            kind := .entailment
            holds := fun f =>
              ∀ xs a b ia ib, (a, ia) ∈ f xs → (b, ib) ∈ f xs → (ia < ib ↔ a < b) }
        holds := tickCompress_meets_order_preserving
        gloss :=
          { requires := "For every input list xs and any two entries (a, ia) and (b, ib) in f xs, ia < ib holds iff a < b."
            rulesOut := "Ordinal assignments that invert or collapse UTC timestamp ordering."
            allows := "Using compressed integer timestamps directly in TLA+ checkpoint monotonicity checks."
            freedom := "Unique order-preserving 1-based compression." }
        settled := .derived }
    ]

@[expose] def tickCompressDeliverable : Deliverable (List Nat → List (Nat × Nat)) where
  record := tickCompressRecord
  explanation := tickCompressExplained
  answers := []
  keeps := (keeps_correct _ []).mpr fun _ h => nomatch h

@[expose] def tickCompressAwaiting : AwaitingImplementation tickCompressDeliverable where
  reason := "Awaiting Checkpoint 1 owner confirmation of rendered restatement before implementing RxDBVerifyCore."

@[expose] def assumedVersionExplained : Explanation assumedVersionRecord where
  shape :=
    { requires := "A pure total function mapping chronological document history (value, rawTicks, isDeleted, version), assumed value, assumed rawTicks, assumed isDeleted, and mismatchVer to resolved version Nat."
      rulesOut := "Partial, effectful, or non-function subjects."
      allows := "Any total function matching AssumedVersionSpec on every input."
      freedom := "Unique function up to extensional equality (O5 .eq)." }
  dom := []
  props :=
    [ { requires := "For every history, aVal, aRawTicks, aIsDel, and mismatchVer: if history contains any entry with exact (aVal, aRawTicks, aIsDel), return the version of the most recent such entry; otherwise, if aRawTicks % 10000 = 0 and history contains any entry matching (aVal, rawTicks / 10000 = aRawTicks / 10000, aIsDel), return the version of the most recent such entry; otherwise return mismatchVer."
        rulesOut := "Returning oldest instead of newest match, applying millisecond fallback when an exact match exists, applying millisecond fallback on sub-millisecond ticks (aRawTicks % 10000 ≠ 0), or ignoring any parameter."
        allows := "Only the unique total resolution function defined by AssumedVersionSpec."
        freedom := "None: two functions meeting this record are extensionally equal (O5 .eq)." } ]
  vocab :=
    [ { requires := "AssumedVersionSpec history aVal aRawTicks aIsDel mismatchVer out fixes out to exact latest match, else ms-aligned latest match iff aRawTicks % 10000 = 0, else mismatchVer."
        rulesOut := "Any deviation from exact-first, ms-aligned-only fallback, or mismatchVer sentinel."
        allows := "Exact deterministic version attribution for push conflict checks."
        freedom := "Uniquely determines out for every input tuple (assumedVersionSpec_unique)." } ]
  restatement := .confirmed (.of "richard")
  consequences :=
    [ { consequence :=
          { name := "exact_match_takes_priority_over_ms_fallback"
            kind := .entailment
            holds := fun f =>
              ∀ h v t d m e,
                h.reverse.find? (exactHistoryMatch v t d) = some e →
                f h v t d m = e.2.2.2 }
        holds := assumedVersion_meets_exact_priority
        gloss :=
          { requires := "Whenever history contains a latest exact match e for (v, t, d), every function meeting the record returns e's version."
            rulesOut := "Millisecond-bucket fallback shadowing an exact 7-digit tick match."
            allows := "Deterministic exact-tick version lookup."
            freedom := "Uniquely fixed to e.2.2.2." }
        settled := .derived }
    , { consequence :=
          { name := "subms_ticks_never_use_ms_fallback"
            kind := .entailment
            holds := fun f =>
              ∀ h v t d m,
                h.reverse.find? (exactHistoryMatch v t d) = none →
                t % 10000 ≠ 0 →
                f h v t d m = m }
        holds := assumedVersion_meets_no_subms
        gloss :=
          { requires := "Whenever no exact match exists and t is not millisecond-aligned (t % 10000 ≠ 0), every function meeting the record returns mismatchVer m."
            rulesOut := "Sub-millisecond assumed timestamps colliding with another version in the same millisecond bucket."
            allows := "Millisecond fallback strictly for millisecond-aligned (JS Date / 3-digit) assumed timestamps."
            freedom := "Uniquely fixed to mismatchVer m." }
        settled := .derived }
    ]

@[expose] def assumedVersionDeliverable :
    Deliverable (List (Nat × Nat × Bool × Nat) → Nat → Nat → Bool → Nat → Nat) where
  record := assumedVersionRecord
  explanation := assumedVersionExplained
  answers := []
  keeps := (keeps_correct _ []).mpr fun _ h => nomatch h

@[expose] def assumedVersionAwaiting : AwaitingImplementation assumedVersionDeliverable where
  reason := "Awaiting Checkpoint 1 owner confirmation of rendered restatement before implementing RxDBVerifyCore."

@[expose] def tlcOutcomeExplained : Explanation tlcOutcomeRecord where
  shape :=
    { requires := "A pure total boolean evaluator mapping expectFailure : Option String, exitCode : Int, and stdout : String to Bool."
      rulesOut := "Partial, effectful, or non-function subjects."
      allows := "Any total function matching TlcOutcomeSpec on every input."
      freedom := "Unique function up to extensional equality (O5 .eq)." }
  dom := []
  props :=
    [ { requires := "For every expectFailure, exitCode, and stdout, f expectFailure exitCode stdout = true iff HealthyTlcOutcome holds: expectFailure = none requires exitCode = 0 and 'Model checking completed. No error has been found.'; some 'Deadlock' requires exitCode = 11 and 'Error: Deadlock reached.'; some 'TraceReachedEnd' requires exitCode = 13 and 'Error: Temporal properties were violated.'; some inv in the closed 6-invariant list requires exitCode = 12 and 'Error: Invariant <inv> is violated.'; any other failure name returns false."
        rulesOut := "Accepting wrong TLC exit codes, missing sentinel lines, unknown invariant/failure names, or refusing valid TLC outcomes."
        allows := "Only the unique total function matching HealthyTlcOutcome at every (expectFailure, exitCode, stdout)."
        freedom := "None: two functions meeting this record are extensionally equal (O5 .eq)." } ]
  vocab :=
    [ { requires := "TlcOutcomeSpec expectFailure exitCode stdout ok holds iff ok = true ↔ HealthyTlcOutcome expectFailure exitCode stdout."
        rulesOut := "Disagreement with HealthyTlcOutcome on any input triple."
        allows := "Exact pass/fail evaluation for both positive and negative TLC traces."
        freedom := "Uniquely determines ok for every input triple." } ]
  restatement := .confirmed (.of "richard")
  consequences :=
    [ { consequence :=
          { name := "refusal_only_on_unhealthy_tlc_outcome"
            kind := .entailment
            holds := fun f => ∀ exp rc out, f exp rc out = false → ¬ HealthyTlcOutcome exp rc out }
        holds := tlcOutcome_refusal_implies_unhealthy
        gloss :=
          { requires := "For every (exp, rc, out), whenever f returns false, HealthyTlcOutcome exp rc out does not hold."
            rulesOut := "Extra refusals on matching TLC runs or always-false evaluators."
            allows := "Refusal strictly on mismatched exit code, missing sentinel, or unknown failure expectation."
            freedom := "Unhealthy outcomes always return false." }
        settled := .derived }
    ]

@[expose] def tlcOutcomeDeliverable : Deliverable (Option String → Int → String → Bool) where
  record := tlcOutcomeRecord
  explanation := tlcOutcomeExplained
  answers := []
  keeps := (keeps_correct _ []).mpr fun _ h => nomatch h

@[expose] def tlcOutcomeAwaiting : AwaitingImplementation tlcOutcomeDeliverable where
  reason := "Awaiting Checkpoint 1 owner confirmation of rendered restatement before implementing RxDBVerifyCore."

end RxDBVerifySpecification.Deliverables
