module

public import LeanIntent.Refinement
public import LeanIntent.TrivialWitnesses
public import RxDBVerifySpecification.Records

public section

namespace RxDBVerifySpecification.Adequacy

open LeanIntent RxDBVerifySpecification.Healthy RxDBVerifySpecification.Spec
  RxDBVerifySpecification.Records

private theorem insert_sorted_exists {α : Type} [LT α]
    (lt_trans : ∀ {a b c : α}, a < b → b < c → a < c)
    (lt_trich : ∀ a b : α, a < b ∨ a = b ∨ b < a)
    (x : α) {ys : List α} (hy : ys.Pairwise (· < ·)) :
    ∃ zs : List α, zs.Pairwise (· < ·) ∧ ∀ a, a ∈ zs ↔ a = x ∨ a ∈ ys := by
  induction ys with
  | nil =>
    exact ⟨[x], List.pairwise_singleton _ _, fun a => by simp⟩
  | cons y ys' ih =>
    have ⟨hyHead, hyTail⟩ := List.pairwise_cons.mp hy
    rcases lt_trich x y with hxy | heq | hyx
    · refine ⟨x :: y :: ys', ?_, fun a => by simp⟩
      refine List.pairwise_cons.mpr ⟨?_, hy⟩
      intro z hz
      rcases List.mem_cons.mp hz with rfl | hz'
      · exact hxy
      · exact lt_trans hxy (hyHead z hz')
    · subst heq
      refine ⟨x :: ys', hy, fun a => ?_⟩
      constructor
      · intro h; exact Or.inr h
      · rintro (rfl | h)
        · exact List.mem_cons_self
        · exact h
    · obtain ⟨zs, hzsP, hzsMem⟩ := ih hyTail
      refine ⟨y :: zs, ?_, fun a => ?_⟩
      · refine List.pairwise_cons.mpr ⟨?_, hzsP⟩
        intro z hz
        rcases (hzsMem z).mp hz with rfl | hz'
        · exact hyx
        · exact hyHead z hz'
      · simp only [List.mem_cons, hzsMem]
        constructor
        · rintro (rfl | rfl | h)
          · exact Or.inr (Or.inl rfl)
          · exact Or.inl rfl
          · exact Or.inr (Or.inr h)
        · rintro (rfl | rfl | h)
          · exact Or.inr (Or.inl rfl)
          · exact Or.inl rfl
          · exact Or.inr (Or.inr h)

private theorem exists_sorted_dedup {α : Type} [LT α]
    (lt_trans : ∀ {a b c : α}, a < b → b < c → a < c)
    (lt_trich : ∀ a b : α, a < b ∨ a = b ∨ b < a)
    (xs : List α) :
    ∃ ys : List α, ys.Pairwise (· < ·) ∧ ∀ a, a ∈ xs ↔ a ∈ ys := by
  induction xs with
  | nil => exact ⟨[], List.Pairwise.nil, fun _ => Iff.rfl⟩
  | cons x xs' ih =>
    obtain ⟨ys, hysP, hysMem⟩ := ih
    obtain ⟨zs, hzsP, hzsMem⟩ := insert_sorted_exists lt_trans lt_trich x hysP
    refine ⟨zs, hzsP, fun a => ?_⟩
    rw [List.mem_cons, hzsMem, hysMem]

private theorem map_fst_zip_range' {α : Type} (ys : List α) (start : Nat) :
    (ys.zip (List.range' start ys.length)).map Prod.fst = ys := by
  induction ys generalizing start with
  | nil => rfl
  | cons y ys' ih =>
    simp [List.range'_succ, ih]

private theorem map_snd_zip_range' {α : Type} (ys : List α) (start : Nat) :
    (ys.zip (List.range' start ys.length)).map Prod.snd = List.range' start ys.length := by
  induction ys generalizing start with
  | nil => rfl
  | cons y ys' ih =>
    simp [List.range'_succ, ih]

private theorem length_zip_range' {α : Type} (ys : List α) (start : Nat) :
    (ys.zip (List.range' start ys.length)).length = ys.length := by
  induction ys generalizing start with
  | nil => rfl
  | cons y ys' ih =>
    simp [List.range'_succ, ih]

private theorem string_lt_trich (a b : String) : a < b ∨ a = b ∨ b < a :=
  Std.lt_trichotomy a b

private theorem nat_lt_trich (a b : Nat) : a < b ∨ a = b ∨ b < a := by
  rcases Nat.lt_trichotomy a b with h | h | h
  · exact Or.inl h
  · exact Or.inr (Or.inl h)
  · exact Or.inr (Or.inr h)

private theorem ordinalCompressSpec_exists (xs : List String) :
    ∃ ps : List (String × Nat), OrdinalCompressSpec xs ps := by
  obtain ⟨ys, hysP, hysMem⟩ := exists_sorted_dedup (fun h1 h2 => Std.lt_trans h1 h2) string_lt_trich xs
  refine ⟨ys.zip (List.range' 1 ys.length), ?_, ?_, ?_⟩
  · unfold KeysSortedStr
    rw [map_fst_zip_range']
    exact hysP
  · intro x
    rw [map_fst_zip_range']
    exact hysMem x
  · unfold ContiguousIdsStr
    rw [map_snd_zip_range', length_zip_range']

private theorem tickCompressSpec_exists (xs : List Nat) :
    ∃ ps : List (Nat × Nat), TickCompressSpec xs ps := by
  obtain ⟨ys, hysP, hysMem⟩ := exists_sorted_dedup (fun h1 h2 => Nat.lt_trans h1 h2) nat_lt_trich xs
  refine ⟨ys.zip (List.range' 1 ys.length), ?_, ?_, ?_⟩
  · unfold KeysSortedNat
    rw [map_fst_zip_range']
    exact hysP
  · intro x
    rw [map_fst_zip_range']
    exact hysMem x
  · unfold ContiguousIdsNat
    rw [map_snd_zip_range', length_zip_range']

@[expose] def sampleInstant : CalendarInstant where
  year := 2026
  month := 1
  day := 1
  upperT := true
  hour := 0
  minute := 0
  second := 0
  fracDigits := []
  offset := .utc true
  yearValid := by decide
  monthValid := by decide
  dayValid := by decide
  hourValid := by decide
  minuteValid := by decide
  secondValid := by decide
  fracLenValid := by decide
  fracDigitsValid := fun _ h => nomatch h
  offsetValid := trivial
  utcInRange := by decide

theorem sampleInstant_format : sampleInstant.format = "2026-01-01T00:00:00Z" := rfl

theorem sampleInstant_healthy : HealthyIso8601 "2026-01-01T00:00:00Z" :=
  ⟨sampleInstant, sampleInstant_format⟩

theorem empty_not_healthyIso8601 : ¬ HealthyIso8601 "" := by
  rintro ⟨inst, hfmt⟩
  have hlen := congrArg (fun s => s.toList.length) hfmt
  simp only [CalendarInstant.format, String.toList_ofList, CalendarInstant.formatChars,
    List.length_append, formatFixedDigits_length] at hlen
  change _ = 0 at hlen
  omega

theorem sampleInstant_ticks_pos : sampleInstant.utcTicks ≠ 0 := by
  decide

theorem samplePath_healthy : HealthyCliPath false "traces/a.json" := by
  refine ⟨false, false, ["traces".toList, "a.json".toList], id, by decide, ?_, ?_, ?_, ?_⟩
  · intro seg hseg
    rcases List.mem_cons.mp hseg with rfl | hseg
    · refine ⟨by decide, by decide, by decide, ?_⟩
      decide
    · rcases List.mem_cons.mp hseg with rfl | hseg
      · refine ⟨by decide, by decide, by decide, ?_⟩
        decide
      · exact nomatch hseg
  · decide
  · intro c hc
    have : c = 't' := by
      simp [joinSlash] at hc
      exact hc.symm
    subst this
    decide
  · intro c hc
    have : c = 'n' := by
      simp [joinSlash] at hc
      exact hc.symm
    subst this
    decide

theorem samplePath_trail_healthy : HealthyCliPath true "traces/" := by
  refine ⟨false, true, ["traces".toList], fun _ => rfl, by decide, ?_, ?_, ?_, ?_⟩
  · intro seg hseg
    rcases List.mem_cons.mp hseg with rfl | hseg
    · refine ⟨by decide, by decide, by decide, ?_⟩
      decide
    · exact nomatch hseg
  · decide
  · intro c hc
    have : c = 't' := by
      simp [joinSlash] at hc
      exact hc.symm
    subst this
    decide
  · intro c hc
    have : c = '/' := by
      simp [joinSlash] at hc
      exact hc.symm
    subst this
    decide

private theorem getLast?_append_right {α : Type} : (l₁ l₂ : List α) → l₂ ≠ [] →
    (l₁ ++ l₂).getLast? = l₂.getLast?
  | [], _, _ => rfl
  | _ :: xs, l₂, h => by
    have hne : xs ++ l₂ ≠ [] := fun hemp => h (List.append_eq_nil_iff.mp hemp).2
    rw [List.cons_append, List.getLast?_cons_of_ne_nil hne]
    exact getLast?_append_right xs l₂ h

private theorem joinSlash_last_ne_slash : {segs : List (List Char)} →
    segs ≠ [] → (∀ seg ∈ segs, HealthyPathSeg seg) →
    (joinSlash segs).getLast? ≠ some '/'
  | [], hne, _ => absurd rfl hne
  | [seg], _, hall => by
    have hseg := hall seg List.mem_cons_self
    intro hlast
    have hmem : '/' ∈ seg := List.mem_of_getLast? hlast
    exact (hseg.2.2.2 '/' hmem).1 rfl
  | seg :: seg2 :: rest, _, hall => by
    have hne' : (seg2 :: rest) ≠ [] := List.cons_ne_nil _ _
    have hall' : ∀ s ∈ seg2 :: rest, HealthyPathSeg s := fun s hs => hall s (List.mem_cons_of_mem seg hs)
    have ih := joinSlash_last_ne_slash hne' hall'
    have hneJoin : joinSlash (seg2 :: rest) ≠ [] := by
      cases rest with
      | nil => exact (hall' seg2 List.mem_cons_self).1
      | cons _ _ =>
        simp only [joinSlash]
        intro hemp
        have := List.append_eq_nil_iff.mp hemp
        exact (hall' seg2 List.mem_cons_self).1 this.1
    intro hlast
    simp only [joinSlash] at hlast
    rw [getLast?_append_right seg ('/' :: joinSlash (seg2 :: rest)) (List.cons_ne_nil '/' _)] at hlast
    rw [List.getLast?_cons_of_ne_nil hneJoin] at hlast
    exact ih hlast

theorem samplePath_trail_unhealthy : ¬ HealthyCliPath false "traces/" := by
  rintro ⟨isAbs, hasTrail, segs, hTrail, hne, hall, hEq, _, _⟩
  have hF : hasTrail = false := by
    cases hasTrail with
    | false => rfl
    | true => exact absurd (hTrail rfl) Bool.false_ne_true
  subst hF
  have hList := congrArg String.toList hEq
  simp only [String.toList_ofList] at hList
  have hLast : "traces/".toList.getLast? = some '/' := by decide
  rw [hList] at hLast
  simp only [Bool.false_eq_true, ↓reduceIte, List.append_nil] at hLast
  have hneJoin : joinSlash segs ≠ [] := by
    cases segs with
    | nil => exact absurd rfl hne
    | cons seg rest =>
      cases rest with
      | nil => exact (hall seg List.mem_cons_self).1
      | cons _ _ =>
        simp only [joinSlash]
        intro hemp
        exact (hall seg List.mem_cons_self).1 (List.append_eq_nil_iff.mp hemp).1
  rw [getLast?_append_right _ _ hneJoin] at hLast
  exact joinSlash_last_ne_slash hne hall hLast

theorem empty_not_healthyCliPath (allowTrailing : Bool) : ¬ HealthyCliPath allowTrailing "" := by
  rintro ⟨isAbs, hasTrail, segs, _, hne, hall, hEq, _, _⟩
  have hList := congrArg String.toList hEq
  simp only [String.toList_ofList] at hList
  have hnil : ((if isAbs then ['/'] else []) ++ joinSlash segs ++
      (if hasTrail then ['/'] else [])) = [] := hList.symm
  have h1 := (List.append_eq_nil_iff.mp hnil).1
  have h2 := (List.append_eq_nil_iff.mp h1).2
  cases segs with
  | nil => exact absurd rfl hne
  | cons seg rest =>
    cases rest with
    | nil => exact (hall seg List.mem_cons_self).1 h2
    | cons _ _ =>
      simp only [joinSlash] at h2
      exact (hall seg List.mem_cons_self).1 (List.append_eq_nil_iff.mp h2).1

theorem sampleIdent_healthy : HealthyTlaIdent false "doc-1" :=
  ⟨Or.inr (by decide), by decide, by decide⟩

theorem sampleIdent_empty_ok : HealthyTlaIdent true "" :=
  ⟨Or.inl rfl, by decide, fun _ h => nomatch h⟩

theorem sampleIdent_empty_bad : ¬ HealthyTlaIdent false "" := by
  rintro ⟨h1, _, _⟩
  rcases h1 with h | h
  · exact Bool.false_ne_true h
  · exact h rfl

theorem sampleIdent_quote_bad (allowEmpty : Bool) : ¬ HealthyTlaIdent allowEmpty "a\"b" := by
  rintro ⟨_, _, hsafe⟩
  have hmem : '"' ∈ "a\"b".toList := by decide
  have := hsafe '"' hmem
  simp [isSafeTlaChar] at this

theorem sampleIdent_bs_bad (allowEmpty : Bool) : ¬ HealthyTlaIdent allowEmpty "a\\b" := by
  rintro ⟨_, _, hsafe⟩
  have hmem : '\\' ∈ "a\\b".toList := by decide
  have := hsafe '\\' hmem
  simp [isSafeTlaChar] at this

theorem sampleIdent_lf_bad (allowEmpty : Bool) : ¬ HealthyTlaIdent allowEmpty "a\nb" := by
  rintro ⟨_, _, hsafe⟩
  have hmem : '\n' ∈ "a\nb".toList := by decide
  have := hsafe '\n' hmem
  simp [isSafeTlaChar] at this

theorem sampleIdent_cr_bad (allowEmpty : Bool) : ¬ HealthyTlaIdent allowEmpty "a\rb" := by
  rintro ⟨_, _, hsafe⟩
  have hmem : '\r' ∈ "a\rb".toList := by decide
  have := hsafe '\r' hmem
  simp [isSafeTlaChar] at this

@[expose] def sampleTlcPassOut : String :=
  "Model checking completed. No error has been found."

@[expose] def sampleTlcDeadlockOut : String :=
  "Error: Deadlock reached."

theorem sampleTlcPass_healthy : HealthyTlcOutcome none 0 sampleTlcPassOut :=
  ⟨rfl, by unfold HasSubstr; decide⟩

theorem sampleTlcPass_badRc : ¬ HealthyTlcOutcome none 1 sampleTlcPassOut := by
  rintro ⟨hrc, _⟩
  exact absurd hrc (by decide)

theorem sampleTlcPass_badOut : ¬ HealthyTlcOutcome none 0 "" := by
  rintro ⟨_, hsub⟩
  exact Bool.false_ne_true hsub

theorem sampleTlcDeadlock_healthy :
    HealthyTlcOutcome (some "Deadlock") 11 sampleTlcDeadlockOut :=
  ⟨rfl, by unfold HasSubstr; decide⟩

theorem sampleTlcDeadlock_badExp :
    ¬ HealthyTlcOutcome (some "Deadlock") 0 sampleTlcPassOut := by
  rintro ⟨hrc, _⟩
  exact absurd hrc (by decide)

private theorem iso8601_meets_iff {f : String → Option Nat} :
    iso8601Record.Meets f ↔ ∀ s, Iso8601Spec s (f s) := by
  simp [IntentRecord.Meets, IntentRecord.Dom, IntentRecord.Props, iso8601Record]

private theorem cliPath_meets_iff {f : Bool → String → Bool} :
    cliPathRecord.Meets f ↔ ∀ b s, CliPathSpec b s (f b s) := by
  simp [IntentRecord.Meets, IntentRecord.Dom, IntentRecord.Props, cliPathRecord]

private theorem tlaIdent_meets_iff {f : Bool → String → Bool} :
    tlaIdentRecord.Meets f ↔ ∀ b s, TlaIdentSpec b s (f b s) := by
  simp [IntentRecord.Meets, IntentRecord.Dom, IntentRecord.Props, tlaIdentRecord]

private theorem ordinalCompress_meets_iff {f : List String → List (String × Nat)} :
    ordinalCompressRecord.Meets f ↔ ∀ xs, OrdinalCompressSpec xs (f xs) := by
  simp only [IntentRecord.Meets, IntentRecord.Dom, IntentRecord.Props, ordinalCompressRecord,
    OrdinalCompressSpec, List.mem_cons, List.not_mem_nil, or_false, forall_eq_or_imp, forall_eq]
  constructor
  · rintro ⟨_, h1, h2, h3⟩ xs
    exact ⟨h1 xs, h2 xs, h3 xs⟩
  · intro h
    exact ⟨(fun _ hx => nomatch hx), fun xs => (h xs).1, fun xs => (h xs).2.1, fun xs => (h xs).2.2⟩

private theorem tickCompress_meets_iff {f : List Nat → List (Nat × Nat)} :
    tickCompressRecord.Meets f ↔ ∀ xs, TickCompressSpec xs (f xs) := by
  simp only [IntentRecord.Meets, IntentRecord.Dom, IntentRecord.Props, tickCompressRecord,
    TickCompressSpec, List.mem_cons, List.not_mem_nil, or_false, forall_eq_or_imp, forall_eq]
  constructor
  · rintro ⟨_, h1, h2, h3⟩ xs
    exact ⟨h1 xs, h2 xs, h3 xs⟩
  · intro h
    exact ⟨(fun _ hx => nomatch hx), fun xs => (h xs).1, fun xs => (h xs).2.1, fun xs => (h xs).2.2⟩

private theorem assumedVersion_meets_iff
    {f : List (Nat × Nat × Bool × Nat) → Nat → Nat → Bool → Nat → Nat} :
    assumedVersionRecord.Meets f ↔ ∀ h v t d m, AssumedVersionSpec h v t d m (f h v t d m) := by
  simp [IntentRecord.Meets, IntentRecord.Dom, IntentRecord.Props, assumedVersionRecord]

private theorem tlcOutcome_meets_iff {f : Option String → Int → String → Bool} :
    tlcOutcomeRecord.Meets f ↔ ∀ e r o, TlcOutcomeSpec e r o (f e r o) := by
  simp [IntentRecord.Meets, IntentRecord.Dom, IntentRecord.Props, tlcOutcomeRecord]

theorem iso8601_o2Run : O2Run iso8601Record := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice iso8601Spec_exists
  exact o2Run_of_meets (iso8601_meets_iff.mpr hf)

theorem iso8601_o2 : O2 iso8601Record := by
  refine (o2_correct _).mpr ⟨⟨fun _ => none, fun _ h => nomatch h⟩, ?_⟩
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · obtain ⟨r, hr⟩ := iso8601Spec_exists ""
    exact ⟨("", r), hr⟩
  · exact nomatch hp

theorem iso8601_o3 : O3 iso8601Record := by
  refine (o3_correct _).mpr ?_
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · refine ⟨fun _ => none, fun h => ?_⟩
    have hnone := (h "2026-01-01T00:00:00Z" sampleInstant.utcTicks).mpr
      ⟨sampleInstant, sampleInstant_format, rfl⟩
    cases hnone
  · exact nomatch hp

theorem iso8601_o4 : O4 iso8601Record := o4_function iso8601Record rfl

theorem iso8601_o5_eq : O5 iso8601Record .eq := by
  refine (o5_correct _ _).mpr fun u v hu hv => ?_
  have hu' := iso8601_meets_iff.mp ⟨hu.1, hu.2⟩
  have hv' := iso8601_meets_iff.mp ⟨hv.1, hv.2⟩
  funext s
  exact iso8601Spec_unique (hu' s) (hv' s)

private theorem iso8601_not_constant {f : String → Option Nat}
    (hc : ∃ v, ∀ s, f s = v) (h : ∀ s, Iso8601Spec s (f s)) : False := by
  obtain ⟨v, hv⟩ := hc
  have h1 : f "2026-01-01T00:00:00Z" = some sampleInstant.utcTicks :=
    (h "2026-01-01T00:00:00Z" sampleInstant.utcTicks).mpr ⟨sampleInstant, sampleInstant_format, rfl⟩
  have h2 : f "" = some sampleInstant.utcTicks := by
    rw [hv "", ← hv "2026-01-01T00:00:00Z", h1]
  have ⟨inst, hfmt, _⟩ := (h "" sampleInstant.utcTicks).mp h2
  exact empty_not_healthyIso8601 ⟨inst, hfmt⟩

theorem iso8601_verdicts : Verdicts iso8601Record [false, false] := by
  refine ⟨fun h => ?_, fun h => ?_, trivial⟩
  · exact iso8601_not_constant ⟨none, fun _ => rfl⟩ (iso8601_meets_iff.mp h)
  · exact iso8601_not_constant ⟨some 0, fun _ => rfl⟩ (iso8601_meets_iff.mp h)

theorem iso8601_metBy_nil : metBy (String → Option Nat) [false, false] = [] := rfl

@[expose] def iso8601Pair : Pair (String → Option Nat) :=
  Pair.whole iso8601Record ⟨"parses exact 7-digit 100ns UTC ticks iff input is a valid in-range ISO-8601 timestamp"
    , fun f => ∀ s, Iso8601Spec s (f s)⟩

theorem iso8601_oPair : OPair iso8601Pair (fun _ => True) := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice iso8601Spec_exists
  exact oPair_of ⟨PUnit.unit, trivial⟩ fun _ _ => ⟨f, trivial, fun _ => hf⟩

theorem iso8601_witnessVerdicts : WitnessVerdicts iso8601Pair [false, false, false, false] := by
  refine ⟨fun h => ?_, fun h => ?_, fun ⟨w, heq, hm⟩ => ?_, fun ⟨w, heq, hm⟩ => ?_, trivial⟩
  · exact iso8601_not_constant ⟨none, fun _ => rfl⟩
      (h (fun _ => none) PUnit.unit trivial fun _ hd => nomatch hd)
  · obtain ⟨w, ⟨v, rfl⟩, hp⟩ := h PUnit.unit trivial
    exact iso8601_not_constant ⟨v, fun _ => rfl⟩ (hp fun _ hd => nomatch hd)
  · subst heq
    exact iso8601_not_constant ⟨none, fun _ => rfl⟩ (hm PUnit.unit trivial fun _ hd => nomatch hd)
  · subst heq
    exact iso8601_not_constant ⟨some 0, fun _ => rfl⟩ (hm PUnit.unit trivial fun _ hd => nomatch hd)

theorem iso8601_healthy_owed :
    ∀ f, iso8601Record.Meets f → ∀ s, HealthyIso8601 s → ∃ t, f s = some t := by
  intro f hf s ⟨inst, hfmt⟩
  exact ⟨inst.utcTicks, (iso8601_meets_iff.mp hf s inst.utcTicks).mpr ⟨inst, hfmt, rfl⟩⟩

theorem iso8601_healthy_model_pos :
    ∃ f s, iso8601Record.Meets f ∧ HealthyIso8601 s ∧ ∃ t, f s = some t := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice iso8601Spec_exists
  have hmeets := iso8601_meets_iff.mpr hf
  exact ⟨f, "2026-01-01T00:00:00Z", hmeets, sampleInstant_healthy,
    iso8601_healthy_owed f hmeets "2026-01-01T00:00:00Z" sampleInstant_healthy⟩

theorem iso8601_healthy_model_neg :
    ∃ (f : String → Option Nat) (s : String), f s = none :=
  ⟨fun _ => none, "2026-01-01T00:00:00Z", rfl⟩

theorem iso8601_exists_unhealthy : ∃ s, ¬ HealthyIso8601 s :=
  ⟨"", empty_not_healthyIso8601⟩

theorem iso8601_refusal_implies_unhealthy :
    ∀ f, iso8601Record.Meets f → ∀ s, f s = none → ¬ HealthyIso8601 s := by
  intro f hf s hnone hhealthy
  obtain ⟨t, ht⟩ := iso8601_healthy_owed f hf s hhealthy
  rw [hnone] at ht
  cases ht

theorem iso8601_extraRefusal_attack :
    ∃ w d : String → Option Nat,
      iso8601Record.Meets w ∧
      (∀ s, s ≠ "2026-01-01T00:00:00Z" → d s = w s) ∧
      d "2026-01-01T00:00:00Z" = none ∧
      ¬ iso8601Record.Meets d := by
  obtain ⟨w, hw⟩ := Classical.axiomOfChoice iso8601Spec_exists
  have hmeets := iso8601_meets_iff.mpr hw
  let d : String → Option Nat := fun s => if s == "2026-01-01T00:00:00Z" then none else w s
  refine ⟨w, d, hmeets, fun s hne => by simp [d, hne], by simp [d], fun hd => ?_⟩
  have hnone : d "2026-01-01T00:00:00Z" = none := by simp [d]
  exact iso8601_refusal_implies_unhealthy d hd "2026-01-01T00:00:00Z" hnone sampleInstant_healthy

theorem iso8601_alwaysRefuse_attack :
    ∃ w : String → Option Nat, iso8601Record.Meets w ∧ ¬ iso8601Record.Meets (fun _ => none) := by
  obtain ⟨w, hw⟩ := Classical.axiomOfChoice iso8601Spec_exists
  exact ⟨w, iso8601_meets_iff.mpr hw, fun h =>
    iso8601_not_constant ⟨none, fun _ => rfl⟩ (iso8601_meets_iff.mp h)⟩

private theorem cliPathSpec_exists (b : Bool) (s : String) : ∃ ok : Bool, CliPathSpec b s ok := by
  by_cases h : HealthyCliPath b s
  · exact ⟨true, by simp [CliPathSpec, h]⟩
  · exact ⟨false, by simp [CliPathSpec, h]⟩

theorem cliPath_o2Run : O2Run cliPathRecord := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice (fun p : Bool × String => cliPathSpec_exists p.1 p.2)
  exact o2Run_of_meets (cliPath_meets_iff.mpr fun b s => hf (b, s))

theorem cliPath_o2 : O2 cliPathRecord := by
  refine (o2_correct _).mpr ⟨⟨fun _ _ => false, fun _ h => nomatch h⟩, ?_⟩
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · exact ⟨(false, "", false), by simp [CliPathSpec, empty_not_healthyCliPath]⟩
  · exact nomatch hp

theorem cliPath_o3 : O3 cliPathRecord := by
  refine (o3_correct _).mpr ?_
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · refine ⟨fun _ _ => false, fun h => ?_⟩
    exact Bool.false_ne_true ((h false "traces/a.json").mpr samplePath_healthy)
  · exact nomatch hp

theorem cliPath_o4 : O4 cliPathRecord := o4_function cliPathRecord rfl

theorem cliPath_o5_eq : O5 cliPathRecord .eq := by
  refine (o5_correct _ _).mpr fun u v hu hv => ?_
  have hu' := cliPath_meets_iff.mp ⟨hu.1, hu.2⟩
  have hv' := cliPath_meets_iff.mp ⟨hv.1, hv.2⟩
  funext b s
  exact Bool.eq_iff_iff.mpr ((hu' b s).trans (hv' b s).symm)

private theorem cliPath_not_blind0 {f : Bool → String → Bool}
    (hb : ∀ b₁ b₂ s, f b₁ s = f b₂ s) (h : ∀ b s, CliPathSpec b s (f b s)) : False := by
  have ht : f true "traces/" = true := (h true "traces/").mpr samplePath_trail_healthy
  have hf : f false "traces/" = true := (hb false true "traces/").trans ht
  exact samplePath_trail_unhealthy ((h false "traces/").mp hf)

private theorem cliPath_not_blind1 {f : Bool → String → Bool}
    (hb : ∀ b s₁ s₂, f b s₁ = f b s₂) (h : ∀ b s, CliPathSpec b s (f b s)) : False := by
  have ht : f false "traces/a.json" = true := (h false "traces/a.json").mpr samplePath_healthy
  have hf : f false "" = true := (hb false "" "traces/a.json").trans ht
  exact empty_not_healthyCliPath false ((h false "").mp hf)

theorem cliPath_verdicts : Verdicts cliPathRecord [false, false, false] := by
  refine ⟨fun h => ?_, fun h => ?_, fun h => ?_, trivial⟩
  · exact cliPath_not_blind1 (fun _ _ _ => rfl) (cliPath_meets_iff.mp h)
  · exact cliPath_not_blind1 (fun _ _ _ => rfl) (cliPath_meets_iff.mp h)
  · exact cliPath_not_blind1 (fun _ _ _ => rfl) (cliPath_meets_iff.mp h)

theorem cliPath_metBy_nil : metBy (Bool → String → Bool) [false, false, false] = [] := rfl

@[expose] def cliPathPair : Pair (Bool → String → Bool) :=
  Pair.whole cliPathRecord ⟨"accepts a CLI or environment path iff it is canonical with no traversal, control chars, or backslashes"
    , fun f => ∀ allowTrailing s, CliPathSpec allowTrailing s (f allowTrailing s)⟩

theorem cliPath_oPair : OPair cliPathPair (fun _ => True) := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice (fun p : Bool × String => cliPathSpec_exists p.1 p.2)
  exact oPair_of ⟨PUnit.unit, trivial⟩ fun _ _ => ⟨fun b s => f (b, s), trivial, fun _ b s => hf (b, s)⟩

theorem cliPath_witnessVerdicts :
    WitnessVerdicts cliPathPair [false, false, false, false, false, false, false, false, false] := by
  refine ⟨fun h => ?_, fun h => ?_, fun h => ?_, fun h => ?_,
    fun ⟨w, heq, hm⟩ => ?_, fun ⟨w, heq, hm⟩ => ?_, fun ⟨w, heq, hm⟩ => ?_,
    fun h => ?_, fun h => ?_, trivial⟩
  · exact cliPath_not_blind1 (fun _ _ _ => rfl)
      (h (fun _ _ => false) PUnit.unit trivial fun _ hd => nomatch hd)
  · obtain ⟨w, ⟨v, rfl⟩, hp⟩ := h PUnit.unit trivial
    exact cliPath_not_blind1 (fun _ _ _ => rfl) (hp fun _ hd => nomatch hd)
  · obtain ⟨w, hb, hp⟩ := h PUnit.unit trivial
    exact cliPath_not_blind0 (fun b₁ b₂ s => congrFun (hb b₁ b₂) s) (hp fun _ hd => nomatch hd)
  · obtain ⟨w, hb, hp⟩ := h PUnit.unit trivial
    exact cliPath_not_blind1 hb (hp fun _ hd => nomatch hd)
  · subst heq
    exact cliPath_not_blind1 (fun _ _ _ => rfl) (hm PUnit.unit trivial fun _ hd => nomatch hd)
  · subst heq
    exact cliPath_not_blind1 (fun _ _ _ => rfl) (hm PUnit.unit trivial fun _ hd => nomatch hd)
  · subst heq
    exact cliPath_not_blind1 (fun _ _ _ => rfl) (hm PUnit.unit trivial fun _ hd => nomatch hd)
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have heq : w false "traces/a.json" = w false "" := hk (false, "traces/a.json", ()) (false, "", ()) rfl
    have ht : w false "traces/a.json" = true := (hspec false "traces/a.json").mpr samplePath_healthy
    exact empty_not_healthyCliPath false ((hspec false "").mp (heq.symm.trans ht))
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have heq : w true "traces/" = w false "traces/" := hk (true, "traces/", ()) (false, "traces/", ()) rfl
    have ht : w true "traces/" = true := (hspec true "traces/").mpr samplePath_trail_healthy
    exact samplePath_trail_unhealthy ((hspec false "traces/").mp (heq.symm.trans ht))

theorem cliPath_healthy_owed :
    ∀ f, cliPathRecord.Meets f → ∀ b s, HealthyCliPath b s → f b s = true := by
  intro f hf b s h
  exact (cliPath_meets_iff.mp hf b s).mpr h

theorem cliPath_healthy_model_pos :
    ∃ f b s, cliPathRecord.Meets f ∧ HealthyCliPath b s ∧ f b s = true := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice (fun p : Bool × String => cliPathSpec_exists p.1 p.2)
  have hmeets := cliPath_meets_iff.mpr fun b s => hf (b, s)
  exact ⟨fun b s => f (b, s), false, "traces/a.json", hmeets, samplePath_healthy,
    cliPath_healthy_owed _ hmeets false "traces/a.json" samplePath_healthy⟩

theorem cliPath_healthy_model_neg :
    ∃ (f : Bool → String → Bool) (b : Bool) (s : String), f b s = false :=
  ⟨fun _ _ => false, false, "traces/a.json", rfl⟩

theorem cliPath_exists_unhealthy : ∃ b s, ¬ HealthyCliPath b s :=
  ⟨false, "", empty_not_healthyCliPath false⟩

theorem cliPath_refusal_implies_unhealthy :
    ∀ f, cliPathRecord.Meets f → ∀ b s, f b s = false → ¬ HealthyCliPath b s := by
  intro f hf b s hfalse hhealthy
  exact Bool.false_ne_true (hfalse.symm.trans (cliPath_healthy_owed f hf b s hhealthy))

theorem cliPath_extraRefusal_attack :
    ∃ w d : Bool → String → Bool,
      cliPathRecord.Meets w ∧
      (∀ b s, (b, s) ≠ (false, "traces/a.json") → d b s = w b s) ∧
      d false "traces/a.json" = false ∧
      ¬ cliPathRecord.Meets d := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice (fun p : Bool × String => cliPathSpec_exists p.1 p.2)
  let w : Bool → String → Bool := fun b s => f (b, s)
  have hmeets : cliPathRecord.Meets w := cliPath_meets_iff.mpr fun b s => hf (b, s)
  let d : Bool → String → Bool := fun b s => if (!b && s == "traces/a.json") then false else w b s
  refine ⟨w, d, hmeets, fun b s hne => ?_, by simp [d], fun hd => ?_⟩
  · have hcond : (!b && s == "traces/a.json") = false := by
      cases b with
      | true => rfl
      | false =>
        have hs : s ≠ "traces/a.json" := fun heq => hne (by rw [heq])
        simp [hs]
    dsimp only [d]
    rw [hcond]
    rfl
  · exact cliPath_refusal_implies_unhealthy d hd false "traces/a.json" (by simp [d]) samplePath_healthy

theorem cliPath_alwaysRefuse_attack :
    ∃ w : Bool → String → Bool, cliPathRecord.Meets w ∧ ¬ cliPathRecord.Meets (fun _ _ => false) := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice (fun p : Bool × String => cliPathSpec_exists p.1 p.2)
  exact ⟨fun b s => f (b, s), cliPath_meets_iff.mpr fun b s => hf (b, s), fun h =>
    cliPath_not_blind1 (fun _ _ _ => rfl) (cliPath_meets_iff.mp h)⟩

private theorem tlaIdentSpec_exists (b : Bool) (s : String) : ∃ ok : Bool, TlaIdentSpec b s ok := by
  by_cases h : HealthyTlaIdent b s
  · exact ⟨true, by simp [TlaIdentSpec, h]⟩
  · exact ⟨false, by simp [TlaIdentSpec, h]⟩

theorem tlaIdent_o2Run : O2Run tlaIdentRecord := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice (fun p : Bool × String => tlaIdentSpec_exists p.1 p.2)
  exact o2Run_of_meets (tlaIdent_meets_iff.mpr fun b s => hf (b, s))

theorem tlaIdent_o2 : O2 tlaIdentRecord := by
  refine (o2_correct _).mpr ⟨⟨fun _ _ => false, fun _ h => nomatch h⟩, ?_⟩
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · exact ⟨(false, "doc-1", true), by simp [TlaIdentSpec, sampleIdent_healthy]⟩
  · exact nomatch hp

theorem tlaIdent_o3 : O3 tlaIdentRecord := by
  refine (o3_correct _).mpr ?_
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · refine ⟨fun _ _ => false, fun h => ?_⟩
    exact Bool.false_ne_true ((h false "doc-1").mpr sampleIdent_healthy)
  · exact nomatch hp

theorem tlaIdent_o4 : O4 tlaIdentRecord := o4_function tlaIdentRecord rfl

theorem tlaIdent_o5_eq : O5 tlaIdentRecord .eq := by
  refine (o5_correct _ _).mpr fun u v hu hv => ?_
  have hu' := tlaIdent_meets_iff.mp ⟨hu.1, hu.2⟩
  have hv' := tlaIdent_meets_iff.mp ⟨hv.1, hv.2⟩
  funext b s
  exact Bool.eq_iff_iff.mpr ((hu' b s).trans (hv' b s).symm)

private theorem tlaIdent_not_blind0 {f : Bool → String → Bool}
    (hb : ∀ b₁ b₂ s, f b₁ s = f b₂ s) (h : ∀ b s, TlaIdentSpec b s (f b s)) : False := by
  have ht : f true "" = true := (h true "").mpr sampleIdent_empty_ok
  have hf : f false "" = true := (hb false true "").trans ht
  exact sampleIdent_empty_bad ((h false "").mp hf)

private theorem tlaIdent_not_blind1 {f : Bool → String → Bool}
    (hb : ∀ b s₁ s₂, f b s₁ = f b s₂) (h : ∀ b s, TlaIdentSpec b s (f b s)) : False := by
  have ht : f false "doc-1" = true := (h false "doc-1").mpr sampleIdent_healthy
  have hf : f false "a\"b" = true := (hb false "a\"b" "doc-1").trans ht
  exact sampleIdent_quote_bad false ((h false "a\"b").mp hf)

theorem tlaIdent_verdicts : Verdicts tlaIdentRecord [false, false, false] := by
  refine ⟨fun h => ?_, fun h => ?_, fun h => ?_, trivial⟩
  · exact tlaIdent_not_blind1 (fun _ _ _ => rfl) (tlaIdent_meets_iff.mp h)
  · exact tlaIdent_not_blind1 (fun _ _ _ => rfl) (tlaIdent_meets_iff.mp h)
  · exact tlaIdent_not_blind1 (fun _ _ _ => rfl) (tlaIdent_meets_iff.mp h)

theorem tlaIdent_metBy_nil : metBy (Bool → String → Bool) [false, false, false] = [] := rfl

@[expose] def tlaIdentPair : Pair (Bool → String → Bool) :=
  Pair.whole tlaIdentRecord ⟨"accepts a TLA+ identifier string iff it uses closed safe ASCII characters within 128 bytes"
    , fun f => ∀ allowEmpty s, TlaIdentSpec allowEmpty s (f allowEmpty s)⟩

theorem tlaIdent_oPair : OPair tlaIdentPair (fun _ => True) := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice (fun p : Bool × String => tlaIdentSpec_exists p.1 p.2)
  exact oPair_of ⟨PUnit.unit, trivial⟩ fun _ _ => ⟨fun b s => f (b, s), trivial, fun _ b s => hf (b, s)⟩

theorem tlaIdent_witnessVerdicts :
    WitnessVerdicts tlaIdentPair [false, false, false, false, false, false, false, false, false] := by
  refine ⟨fun h => ?_, fun h => ?_, fun h => ?_, fun h => ?_,
    fun ⟨w, heq, hm⟩ => ?_, fun ⟨w, heq, hm⟩ => ?_, fun ⟨w, heq, hm⟩ => ?_,
    fun h => ?_, fun h => ?_, trivial⟩
  · exact tlaIdent_not_blind1 (fun _ _ _ => rfl)
      (h (fun _ _ => false) PUnit.unit trivial fun _ hd => nomatch hd)
  · obtain ⟨w, ⟨v, rfl⟩, hp⟩ := h PUnit.unit trivial
    exact tlaIdent_not_blind1 (fun _ _ _ => rfl) (hp fun _ hd => nomatch hd)
  · obtain ⟨w, hb, hp⟩ := h PUnit.unit trivial
    exact tlaIdent_not_blind0 (fun b₁ b₂ s => congrFun (hb b₁ b₂) s) (hp fun _ hd => nomatch hd)
  · obtain ⟨w, hb, hp⟩ := h PUnit.unit trivial
    exact tlaIdent_not_blind1 hb (hp fun _ hd => nomatch hd)
  · subst heq
    exact tlaIdent_not_blind1 (fun _ _ _ => rfl) (hm PUnit.unit trivial fun _ hd => nomatch hd)
  · subst heq
    exact tlaIdent_not_blind1 (fun _ _ _ => rfl) (hm PUnit.unit trivial fun _ hd => nomatch hd)
  · subst heq
    exact tlaIdent_not_blind1 (fun _ _ _ => rfl) (hm PUnit.unit trivial fun _ hd => nomatch hd)
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have heq : w false "doc-1" = w false "a\"b" := hk (false, "doc-1", ()) (false, "a\"b", ()) rfl
    have ht : w false "doc-1" = true := (hspec false "doc-1").mpr sampleIdent_healthy
    exact sampleIdent_quote_bad false ((hspec false "a\"b").mp (heq.symm.trans ht))
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have heq : w true "" = w false "" := hk (true, "", ()) (false, "", ()) rfl
    have ht : w true "" = true := (hspec true "").mpr sampleIdent_empty_ok
    exact sampleIdent_empty_bad ((hspec false "").mp (heq.symm.trans ht))

theorem tlaIdent_healthy_owed :
    ∀ f, tlaIdentRecord.Meets f → ∀ b s, HealthyTlaIdent b s → f b s = true := by
  intro f hf b s h
  exact (tlaIdent_meets_iff.mp hf b s).mpr h

theorem tlaIdent_healthy_model_pos :
    ∃ f b s, tlaIdentRecord.Meets f ∧ HealthyTlaIdent b s ∧ f b s = true := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice (fun p : Bool × String => tlaIdentSpec_exists p.1 p.2)
  have hmeets := tlaIdent_meets_iff.mpr fun b s => hf (b, s)
  exact ⟨fun b s => f (b, s), false, "doc-1", hmeets, sampleIdent_healthy,
    tlaIdent_healthy_owed _ hmeets false "doc-1" sampleIdent_healthy⟩

theorem tlaIdent_healthy_model_neg :
    ∃ (f : Bool → String → Bool) (b : Bool) (s : String), f b s = false :=
  ⟨fun _ _ => false, false, "doc-1", rfl⟩

theorem tlaIdent_exists_unhealthy : ∃ b s, ¬ HealthyTlaIdent b s :=
  ⟨false, "", sampleIdent_empty_bad⟩

theorem tlaIdent_refusal_implies_unhealthy :
    ∀ f, tlaIdentRecord.Meets f → ∀ b s, f b s = false → ¬ HealthyTlaIdent b s := by
  intro f hf b s hfalse hhealthy
  exact Bool.false_ne_true (hfalse.symm.trans (tlaIdent_healthy_owed f hf b s hhealthy))

theorem tlaIdent_extraRefusal_attack :
    ∃ w d : Bool → String → Bool,
      tlaIdentRecord.Meets w ∧
      (∀ b s, (b, s) ≠ (false, "doc-1") → d b s = w b s) ∧
      d false "doc-1" = false ∧
      ¬ tlaIdentRecord.Meets d := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice (fun p : Bool × String => tlaIdentSpec_exists p.1 p.2)
  let w : Bool → String → Bool := fun b s => f (b, s)
  have hmeets : tlaIdentRecord.Meets w := tlaIdent_meets_iff.mpr fun b s => hf (b, s)
  let d : Bool → String → Bool := fun b s => if (!b && s == "doc-1") then false else w b s
  refine ⟨w, d, hmeets, fun b s hne => ?_, by simp [d], fun hd => ?_⟩
  · have hcond : (!b && s == "doc-1") = false := by
      cases b with
      | true => rfl
      | false =>
        have hs : s ≠ "doc-1" := fun heq => hne (by rw [heq])
        simp [hs]
    dsimp only [d]
    rw [hcond]
    rfl
  · exact tlaIdent_refusal_implies_unhealthy d hd false "doc-1" (by simp [d]) sampleIdent_healthy

theorem tlaIdent_alwaysRefuse_attack :
    ∃ w : Bool → String → Bool, tlaIdentRecord.Meets w ∧ ¬ tlaIdentRecord.Meets (fun _ _ => false) := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice (fun p : Bool × String => tlaIdentSpec_exists p.1 p.2)
  exact ⟨fun b s => f (b, s), tlaIdent_meets_iff.mpr fun b s => hf (b, s), fun h =>
    tlaIdent_not_blind1 (fun _ _ _ => rfl) (tlaIdent_meets_iff.mp h)⟩

theorem tlaIdent_spliceInjection_attacks :
    ∃ w : Bool → String → Bool,
      tlaIdentRecord.Meets w ∧
      (∀ d : Bool → String → Bool, d true "a\"b" = true → ¬ tlaIdentRecord.Meets d) ∧
      (∀ d : Bool → String → Bool, d true "a\\b" = true → ¬ tlaIdentRecord.Meets d) ∧
      (∀ d : Bool → String → Bool, d true "a\nb" = true → ¬ tlaIdentRecord.Meets d) ∧
      (∀ d : Bool → String → Bool, d true "a\rb" = true → ¬ tlaIdentRecord.Meets d) := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice (fun p : Bool × String => tlaIdentSpec_exists p.1 p.2)
  refine ⟨fun b s => f (b, s), tlaIdent_meets_iff.mpr fun b s => hf (b, s), ?_, ?_, ?_, ?_⟩
  · intro d htrue hmeets
    exact sampleIdent_quote_bad true ((tlaIdent_meets_iff.mp hmeets true "a\"b").mp htrue)
  · intro d htrue hmeets
    exact sampleIdent_bs_bad true ((tlaIdent_meets_iff.mp hmeets true "a\\b").mp htrue)
  · intro d htrue hmeets
    exact sampleIdent_lf_bad true ((tlaIdent_meets_iff.mp hmeets true "a\nb").mp htrue)
  · intro d htrue hmeets
    exact sampleIdent_cr_bad true ((tlaIdent_meets_iff.mp hmeets true "a\rb").mp htrue)

theorem ordinalCompress_o2Run : O2Run ordinalCompressRecord := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice ordinalCompressSpec_exists
  exact o2Run_of_meets (ordinalCompress_meets_iff.mpr hf)

theorem ordinalCompress_o2 : O2 ordinalCompressRecord := by
  refine (o2_correct _).mpr ⟨⟨fun _ => [], fun _ h => nomatch h⟩, ?_⟩
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · exact ⟨[], List.Pairwise.nil⟩
  rcases List.mem_cons.mp hp with rfl | hp
  · exact ⟨([], []), fun _ => Iff.rfl⟩
  rcases List.mem_cons.mp hp with rfl | hp
  · exact ⟨[], rfl⟩
  exact nomatch hp

private theorem not_b_lt_a : ¬ ("b" : String) < "a" := by
  intro h
  have h1 : "b".toByteArray.data.toList < "a".toByteArray.data.toList := h
  change [98] < [97] at h1
  cases h1 with
  | rel hlt => exact absurd hlt (by decide)

theorem ordinalCompress_o3 : O3 ordinalCompressRecord := by
  refine (o3_correct _).mpr ?_
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · refine ⟨fun _ => [("b", 1), ("a", 2)], fun h => ?_⟩
    have hlt : ("b" : String) < "a" :=
      List.rel_of_pairwise_cons (h []) (List.mem_singleton.mpr rfl)
    exact not_b_lt_a hlt
  rcases List.mem_cons.mp hp with rfl | hp
  · refine ⟨fun _ => [], fun h => ?_⟩
    have hmem : "a" ∈ ([] : List (String × Nat)).map Prod.fst :=
      (h ["a"] "a").mp List.mem_cons_self
    exact List.not_mem_nil hmem
  rcases List.mem_cons.mp hp with rfl | hp
  · refine ⟨fun _ => [("a", 0)], fun h => ?_⟩
    have h0 := h []
    simp [ContiguousIdsStr] at h0
  exact nomatch hp

theorem ordinalCompress_o4 : O4 ordinalCompressRecord := o4_function ordinalCompressRecord rfl

theorem ordinalCompress_o5_eq : O5 ordinalCompressRecord .eq := by
  refine (o5_correct _ _).mpr fun u v hu hv => ?_
  have hu' := ordinalCompress_meets_iff.mp ⟨hu.1, hu.2⟩
  have hv' := ordinalCompress_meets_iff.mp ⟨hv.1, hv.2⟩
  funext xs
  exact ordinalCompressSpec_unique (hu' xs) (hv' xs)

private theorem exactKeysStr_not_const {f : List String → List (String × Nat)}
    (hc : ∃ v, ∀ xs, f xs = v) (h : ∀ xs, ExactKeysStr xs (f xs)) : False := by
  obtain ⟨v, hv⟩ := hc
  have hIn : "a" ∈ v.map Prod.fst := by
    rw [← hv ["a"]]
    exact (h ["a"] "a").mp List.mem_cons_self
  have hInNil : "a" ∈ ([] : List String) := (h [] "a").mpr (by rw [hv []]; exact hIn)
  exact List.not_mem_nil hInNil

private theorem exactKeysStr_not_lengthOnly {f : List String → List (String × Nat)}
    (heq : f ["a"] = f ["b"]) (h : ∀ xs, ExactKeysStr xs (f xs)) : False := by
  have hInA : "a" ∈ (f ["a"]).map Prod.fst := (h ["a"] "a").mp List.mem_cons_self
  rw [heq] at hInA
  have hInB : "a" ∈ ["b"] := (h ["b"] "a").mpr hInA
  have hEq : ("a" : String) = "b" := List.mem_singleton.mp hInB
  exact absurd hEq (by decide)

theorem ordinalCompress_verdicts : Verdicts ordinalCompressRecord [false] := by
  refine ⟨fun h => ?_, trivial⟩
  exact exactKeysStr_not_const ⟨[], fun _ => rfl⟩ (fun xs => (ordinalCompress_meets_iff.mp h xs).2.1)

theorem ordinalCompress_metBy_nil : metBy (List String → List (String × Nat)) [false] = [] := rfl

@[expose] def ordinalSortedPair : Pair (List String → List (String × Nat)) :=
  Pair.whole ordinalCompressRecord ⟨"keys are strictly ascending in ordinal string order"
    , fun f => ∀ xs, KeysSortedStr (f xs)⟩

@[expose] def ordinalExactPair : Pair (List String → List (String × Nat)) :=
  Pair.whole ordinalCompressRecord ⟨"preserves the exact set of distinct input keys"
    , fun f => ∀ xs, ExactKeysStr xs (f xs)⟩

@[expose] def ordinalContiguousPair : Pair (List String → List (String × Nat)) :=
  Pair.whole ordinalCompressRecord ⟨"assigns contiguous 1-based identifiers"
    , fun f => ∀ xs, ContiguousIdsStr (f xs)⟩

@[expose] def ordinalFullPair : Pair (List String → List (String × Nat)) :=
  ⟨PUnit, fun _ => True, fun _ f => ordinalCompressRecord.Meets f⟩

theorem ordinalSorted_oPair : OPair ordinalSortedPair (fun _ => True) :=
  oPair_of ⟨PUnit.unit, trivial⟩ fun _ _ => ⟨fun _ => [], trivial, fun _ _ => List.Pairwise.nil⟩

theorem ordinalExact_oPair : OPair ordinalExactPair (fun _ => True) := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice ordinalCompressSpec_exists
  exact oPair_of ⟨PUnit.unit, trivial⟩ fun _ _ => ⟨f, trivial, fun _ xs => (hf xs).2.1⟩

theorem ordinalContiguous_oPair : OPair ordinalContiguousPair (fun _ => True) :=
  oPair_of ⟨PUnit.unit, trivial⟩ fun _ _ => ⟨fun _ => [], trivial, fun _ _ => rfl⟩

theorem ordinalFull_oPair : OPair ordinalFullPair (fun _ => True) := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice ordinalCompressSpec_exists
  exact oPair_of ⟨PUnit.unit, trivial⟩ fun _ _ => ⟨f, trivial, ordinalCompress_meets_iff.mpr hf⟩

theorem ordinalSorted_witnessVerdicts :
    WitnessVerdicts ordinalSortedPair [false, true, true, true] := by
  refine ⟨fun h => ?_,
    fun _ _ => ⟨fun _ => [], ⟨[], rfl⟩, fun _ _ => List.Pairwise.nil⟩,
    ⟨fun _ => [], rfl, fun _ _ _ _ => List.Pairwise.nil⟩,
    fun _ _ => ⟨fun _ => [], fun _ _ _ => rfl, fun _ _ => List.Pairwise.nil⟩,
    trivial⟩
  have hlt : ("b" : String) < "a" :=
    List.rel_of_pairwise_cons
      (h (fun _ => [("b", 1), ("a", 2)]) PUnit.unit trivial (fun _ hd => nomatch hd) [])
      (List.mem_singleton.mpr rfl)
  exact not_b_lt_a hlt

theorem ordinalExact_witnessVerdicts :
    WitnessVerdicts ordinalExactPair [false, false, false, false] := by
  refine ⟨fun h => ?_, fun h => ?_, fun ⟨w, heq, hm⟩ => ?_, fun h => ?_, trivial⟩
  · exact exactKeysStr_not_const ⟨[], fun _ => rfl⟩
      (h (fun _ => []) PUnit.unit trivial fun _ hd => nomatch hd)
  · obtain ⟨w, ⟨v, rfl⟩, hp⟩ := h PUnit.unit trivial
    exact exactKeysStr_not_const ⟨v, fun _ => rfl⟩ (hp fun _ hd => nomatch hd)
  · subst heq
    exact exactKeysStr_not_const ⟨[], fun _ => rfl⟩ (hm PUnit.unit trivial fun _ hd => nomatch hd)
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    exact exactKeysStr_not_lengthOnly (hk (["a"], ()) (["b"], ()) rfl) (hp fun _ hd => nomatch hd)

theorem ordinalContiguous_witnessVerdicts :
    WitnessVerdicts ordinalContiguousPair [false, true, true, true] := by
  refine ⟨fun h => ?_,
    fun _ _ => ⟨fun _ => [], ⟨[], rfl⟩, fun _ _ => rfl⟩,
    ⟨fun _ => [], rfl, fun _ _ _ _ => rfl⟩,
    fun _ _ => ⟨fun _ => [], fun _ _ _ => rfl, fun _ _ => rfl⟩,
    trivial⟩
  have h0 := h (fun _ => [("a", 0)]) PUnit.unit trivial (fun _ hd => nomatch hd) []
  simp [ContiguousIdsStr] at h0

theorem ordinalFull_witnessVerdicts :
    WitnessVerdicts ordinalFullPair [false, false, false, false] := by
  refine ⟨fun h => ?_, fun h => ?_, fun ⟨w, heq, hm⟩ => ?_, fun h => ?_, trivial⟩
  · exact exactKeysStr_not_const ⟨[], fun _ => rfl⟩
      (fun xs => (ordinalCompress_meets_iff.mp (h (fun _ => []) PUnit.unit trivial) xs).2.1)
  · obtain ⟨w, ⟨v, rfl⟩, hp⟩ := h PUnit.unit trivial
    exact exactKeysStr_not_const ⟨v, fun _ => rfl⟩
      (fun xs => (ordinalCompress_meets_iff.mp hp xs).2.1)
  · subst heq
    exact exactKeysStr_not_const ⟨[], fun _ => rfl⟩
      (fun xs => (ordinalCompress_meets_iff.mp (hm PUnit.unit trivial) xs).2.1)
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    exact exactKeysStr_not_lengthOnly (hk (["a"], ()) (["b"], ()) rfl)
      (fun xs => (ordinalCompress_meets_iff.mp hp xs).2.1)

theorem tickCompress_o2Run : O2Run tickCompressRecord := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice tickCompressSpec_exists
  exact o2Run_of_meets (tickCompress_meets_iff.mpr hf)

theorem tickCompress_o2 : O2 tickCompressRecord := by
  refine (o2_correct _).mpr ⟨⟨fun _ => [], fun _ h => nomatch h⟩, ?_⟩
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · exact ⟨[], List.Pairwise.nil⟩
  rcases List.mem_cons.mp hp with rfl | hp
  · exact ⟨([], []), fun _ => Iff.rfl⟩
  rcases List.mem_cons.mp hp with rfl | hp
  · exact ⟨[], rfl⟩
  exact nomatch hp

theorem tickCompress_o3 : O3 tickCompressRecord := by
  refine (o3_correct _).mpr ?_
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · refine ⟨fun _ => [(2, 1), (1, 2)], fun h => ?_⟩
    have hlt : (2 : Nat) < 1 :=
      List.rel_of_pairwise_cons (h []) (List.mem_singleton.mpr rfl)
    omega
  rcases List.mem_cons.mp hp with rfl | hp
  · refine ⟨fun _ => [], fun h => ?_⟩
    have hmem : (0 : Nat) ∈ ([] : List (Nat × Nat)).map Prod.fst :=
      (h [0] 0).mp List.mem_cons_self
    exact List.not_mem_nil hmem
  rcases List.mem_cons.mp hp with rfl | hp
  · refine ⟨fun _ => [(0, 0)], fun h => ?_⟩
    have h0 := h []
    simp [ContiguousIdsNat] at h0
  exact nomatch hp

theorem tickCompress_o4 : O4 tickCompressRecord := o4_function tickCompressRecord rfl

theorem tickCompress_o5_eq : O5 tickCompressRecord .eq := by
  refine (o5_correct _ _).mpr fun u v hu hv => ?_
  have hu' := tickCompress_meets_iff.mp ⟨hu.1, hu.2⟩
  have hv' := tickCompress_meets_iff.mp ⟨hv.1, hv.2⟩
  funext xs
  exact tickCompressSpec_unique (hu' xs) (hv' xs)

private theorem exactKeysNat_not_const {f : List Nat → List (Nat × Nat)}
    (hc : ∃ v, ∀ xs, f xs = v) (h : ∀ xs, ExactKeysNat xs (f xs)) : False := by
  obtain ⟨v, hv⟩ := hc
  have hIn : (0 : Nat) ∈ v.map Prod.fst := by
    rw [← hv [0]]
    exact (h [0] 0).mp List.mem_cons_self
  have hInNil : (0 : Nat) ∈ ([] : List Nat) := (h [] 0).mpr (by rw [hv []]; exact hIn)
  exact List.not_mem_nil hInNil

private theorem exactKeysNat_not_lengthOnly {f : List Nat → List (Nat × Nat)}
    (heq : f [0] = f [1]) (h : ∀ xs, ExactKeysNat xs (f xs)) : False := by
  have hIn0 : (0 : Nat) ∈ (f [0]).map Prod.fst := (h [0] 0).mp List.mem_cons_self
  rw [heq] at hIn0
  have hIn1 : (0 : Nat) ∈ [1] := (h [1] 0).mpr hIn0
  have hEq : (0 : Nat) = 1 := List.mem_singleton.mp hIn1
  omega

theorem tickCompress_verdicts : Verdicts tickCompressRecord [false] := by
  refine ⟨fun h => ?_, trivial⟩
  exact exactKeysNat_not_const ⟨[], fun _ => rfl⟩ (fun xs => (tickCompress_meets_iff.mp h xs).2.1)

theorem tickCompress_metBy_nil : metBy (List Nat → List (Nat × Nat)) [false] = [] := rfl

@[expose] def tickSortedPair : Pair (List Nat → List (Nat × Nat)) :=
  Pair.whole tickCompressRecord ⟨"keys are strictly ascending in numeric tick order"
    , fun f => ∀ xs, KeysSortedNat (f xs)⟩

@[expose] def tickExactPair : Pair (List Nat → List (Nat × Nat)) :=
  Pair.whole tickCompressRecord ⟨"preserves the exact set of distinct input ticks"
    , fun f => ∀ xs, ExactKeysNat xs (f xs)⟩

@[expose] def tickContiguousPair : Pair (List Nat → List (Nat × Nat)) :=
  Pair.whole tickCompressRecord ⟨"assigns contiguous 1-based identifiers"
    , fun f => ∀ xs, ContiguousIdsNat (f xs)⟩

@[expose] def tickFullPair : Pair (List Nat → List (Nat × Nat)) :=
  ⟨PUnit, fun _ => True, fun _ f => tickCompressRecord.Meets f⟩

theorem tickSorted_oPair : OPair tickSortedPair (fun _ => True) :=
  oPair_of ⟨PUnit.unit, trivial⟩ fun _ _ => ⟨fun _ => [], trivial, fun _ _ => List.Pairwise.nil⟩

theorem tickExact_oPair : OPair tickExactPair (fun _ => True) := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice tickCompressSpec_exists
  exact oPair_of ⟨PUnit.unit, trivial⟩ fun _ _ => ⟨f, trivial, fun _ xs => (hf xs).2.1⟩

theorem tickContiguous_oPair : OPair tickContiguousPair (fun _ => True) :=
  oPair_of ⟨PUnit.unit, trivial⟩ fun _ _ => ⟨fun _ => [], trivial, fun _ _ => rfl⟩

theorem tickFull_oPair : OPair tickFullPair (fun _ => True) := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice tickCompressSpec_exists
  exact oPair_of ⟨PUnit.unit, trivial⟩ fun _ _ => ⟨f, trivial, tickCompress_meets_iff.mpr hf⟩

theorem tickSorted_witnessVerdicts :
    WitnessVerdicts tickSortedPair [false, true, true, true] := by
  refine ⟨fun h => ?_,
    fun _ _ => ⟨fun _ => [], ⟨[], rfl⟩, fun _ _ => List.Pairwise.nil⟩,
    ⟨fun _ => [], rfl, fun _ _ _ _ => List.Pairwise.nil⟩,
    fun _ _ => ⟨fun _ => [], fun _ _ _ => rfl, fun _ _ => List.Pairwise.nil⟩,
    trivial⟩
  have hlt : (2 : Nat) < 1 :=
    List.rel_of_pairwise_cons
      (h (fun _ => [(2, 1), (1, 2)]) PUnit.unit trivial (fun _ hd => nomatch hd) [])
      (List.mem_singleton.mpr rfl)
  omega

theorem tickExact_witnessVerdicts :
    WitnessVerdicts tickExactPair [false, false, false, false] := by
  refine ⟨fun h => ?_, fun h => ?_, fun ⟨w, heq, hm⟩ => ?_, fun h => ?_, trivial⟩
  · exact exactKeysNat_not_const ⟨[], fun _ => rfl⟩
      (h (fun _ => []) PUnit.unit trivial fun _ hd => nomatch hd)
  · obtain ⟨w, ⟨v, rfl⟩, hp⟩ := h PUnit.unit trivial
    exact exactKeysNat_not_const ⟨v, fun _ => rfl⟩ (hp fun _ hd => nomatch hd)
  · subst heq
    exact exactKeysNat_not_const ⟨[], fun _ => rfl⟩ (hm PUnit.unit trivial fun _ hd => nomatch hd)
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    exact exactKeysNat_not_lengthOnly (hk ([(0 : Nat)], ()) ([(1 : Nat)], ()) rfl) (hp fun _ hd => nomatch hd)

theorem tickContiguous_witnessVerdicts :
    WitnessVerdicts tickContiguousPair [false, true, true, true] := by
  refine ⟨fun h => ?_,
    fun _ _ => ⟨fun _ => [], ⟨[], rfl⟩, fun _ _ => rfl⟩,
    ⟨fun _ => [], rfl, fun _ _ _ _ => rfl⟩,
    fun _ _ => ⟨fun _ => [], fun _ _ _ => rfl, fun _ _ => rfl⟩,
    trivial⟩
  have h0 := h (fun _ => [(0, 0)]) PUnit.unit trivial (fun _ hd => nomatch hd) []
  simp [ContiguousIdsNat] at h0

theorem tickFull_witnessVerdicts :
    WitnessVerdicts tickFullPair [false, false, false, false] := by
  refine ⟨fun h => ?_, fun h => ?_, fun ⟨w, heq, hm⟩ => ?_, fun h => ?_, trivial⟩
  · exact exactKeysNat_not_const ⟨[], fun _ => rfl⟩
      (fun xs => (tickCompress_meets_iff.mp (h (fun _ => []) PUnit.unit trivial) xs).2.1)
  · obtain ⟨w, ⟨v, rfl⟩, hp⟩ := h PUnit.unit trivial
    exact exactKeysNat_not_const ⟨v, fun _ => rfl⟩
      (fun xs => (tickCompress_meets_iff.mp hp xs).2.1)
  · subst heq
    exact exactKeysNat_not_const ⟨[], fun _ => rfl⟩
      (fun xs => (tickCompress_meets_iff.mp (hm PUnit.unit trivial) xs).2.1)
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    exact exactKeysNat_not_lengthOnly (hk ([(0 : Nat)], ()) ([(1 : Nat)], ()) rfl)
      (fun xs => (tickCompress_meets_iff.mp hp xs).2.1)

private theorem assumedVersionSpec_exists (h : List (Nat × Nat × Bool × Nat))
    (v t : Nat) (d : Bool) (m : Nat) : ∃ out : Nat, AssumedVersionSpec h v t d m out := by
  unfold AssumedVersionSpec
  cases h.reverse.find? (exactHistoryMatch v t d) with
  | some e => exact ⟨e.2.2.2, rfl⟩
  | none =>
    by_cases hmod : t % 10000 = 0
    · simp only [hmod, ↓reduceIte]
      cases h.reverse.find? (msHistoryMatch v t d) with
      | some e => exact ⟨e.2.2.2, rfl⟩
      | none => exact ⟨m, rfl⟩
    · simp only [hmod, ↓reduceIte]
      exact ⟨m, rfl⟩

theorem assumedVersion_o2Run : O2Run assumedVersionRecord := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice
    (fun p : List (Nat × Nat × Bool × Nat) × Nat × Nat × Bool × Nat =>
      assumedVersionSpec_exists p.1 p.2.1 p.2.2.1 p.2.2.2.1 p.2.2.2.2)
  exact o2Run_of_meets (assumedVersion_meets_iff.mpr fun h v t d m => hf (h, v, t, d, m))

theorem assumedVersion_o2 : O2 assumedVersionRecord := by
  refine (o2_correct _).mpr ⟨⟨fun _ _ _ _ _ => 0, fun _ h => nomatch h⟩, ?_⟩
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · exact ⟨([], 0, 0, false, 0, 0), by simp [AssumedVersionSpec]⟩
  · exact nomatch hp

theorem assumedVersion_o3 : O3 assumedVersionRecord := by
  refine (o3_correct _).mpr ?_
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · refine ⟨fun _ _ _ _ _ => 0, fun h => ?_⟩
    have h1 := h [] 0 0 false 1
    simp [AssumedVersionSpec] at h1
  · exact nomatch hp

theorem assumedVersion_o4 : O4 assumedVersionRecord := o4_function assumedVersionRecord rfl

theorem assumedVersion_o5_eq : O5 assumedVersionRecord .eq := by
  refine (o5_correct _ _).mpr fun u v hu hv => ?_
  have hu' := assumedVersion_meets_iff.mp ⟨hu.1, hu.2⟩
  have hv' := assumedVersion_meets_iff.mp ⟨hv.1, hv.2⟩
  funext h aVal aRaw aDel m
  exact assumedVersionSpec_unique (hu' h aVal aRaw aDel m) (hv' h aVal aRaw aDel m)

private theorem assumedVersion_eval_match
    {f : List (Nat × Nat × Bool × Nat) → Nat → Nat → Bool → Nat → Nat}
    (hf : ∀ h v t d m, AssumedVersionSpec h v t d m (f h v t d m)) :
    f [(1, 10000, false, 7)] 1 10000 false 99 = 7 := by
  have := hf [(1, 10000, false, 7)] 1 10000 false 99
  simpa [AssumedVersionSpec, exactHistoryMatch] using this

private theorem assumedVersion_eval_empty
    {f : List (Nat × Nat × Bool × Nat) → Nat → Nat → Bool → Nat → Nat}
    (hf : ∀ h v t d m, AssumedVersionSpec h v t d m (f h v t d m)) (v t : Nat) (d : Bool) (m : Nat) :
    f [] v t d m = m := by
  have := hf [] v t d m
  by_cases hmod : t % 10000 = 0 <;> simp [AssumedVersionSpec, hmod] at this <;> exact this

private theorem assumedVersion_eval_miss_val
    {f : List (Nat × Nat × Bool × Nat) → Nat → Nat → Bool → Nat → Nat}
    (hf : ∀ h v t d m, AssumedVersionSpec h v t d m (f h v t d m)) :
    f [(1, 10000, false, 7)] 2 10000 false 99 = 99 := by
  have := hf [(1, 10000, false, 7)] 2 10000 false 99
  simpa [AssumedVersionSpec, exactHistoryMatch, msHistoryMatch] using this

private theorem assumedVersion_eval_miss_ticks
    {f : List (Nat × Nat × Bool × Nat) → Nat → Nat → Bool → Nat → Nat}
    (hf : ∀ h v t d m, AssumedVersionSpec h v t d m (f h v t d m)) :
    f [(1, 10000, false, 7)] 1 20000 false 99 = 99 := by
  have := hf [(1, 10000, false, 7)] 1 20000 false 99
  simpa [AssumedVersionSpec, exactHistoryMatch, msHistoryMatch] using this

private theorem assumedVersion_eval_miss_del
    {f : List (Nat × Nat × Bool × Nat) → Nat → Nat → Bool → Nat → Nat}
    (hf : ∀ h v t d m, AssumedVersionSpec h v t d m (f h v t d m)) :
    f [(1, 10000, false, 7)] 1 10000 true 99 = 99 := by
  have := hf [(1, 10000, false, 7)] 1 10000 true 99
  simpa [AssumedVersionSpec, exactHistoryMatch, msHistoryMatch] using this

private theorem assumedVersion_eval_miss_hist
    {f : List (Nat × Nat × Bool × Nat) → Nat → Nat → Bool → Nat → Nat}
    (hf : ∀ h v t d m, AssumedVersionSpec h v t d m (f h v t d m)) :
    f [(2, 10000, false, 7)] 1 10000 false 99 = 99 := by
  have := hf [(2, 10000, false, 7)] 1 10000 false 99
  simpa [AssumedVersionSpec, exactHistoryMatch, msHistoryMatch] using this

theorem assumedVersion_verdicts : Verdicts assumedVersionRecord [false, false, false, false] := by
  refine ⟨fun h => ?_, fun h => ?_, fun h => ?_, fun h => ?_, trivial⟩
  · have h1 := assumedVersion_eval_empty (assumedVersion_meets_iff.mp h) 0 0 false 1
    exact absurd h1 (by decide)
  · have h1 := assumedVersion_eval_empty (assumedVersion_meets_iff.mp h) 0 0 false 1
    exact absurd h1 (by decide)
  · have h1 := assumedVersion_eval_empty (assumedVersion_meets_iff.mp h) 0 0 false 1
    exact absurd h1 (by decide)
  · have h1 := assumedVersion_eval_match (assumedVersion_meets_iff.mp h)
    exact absurd h1 (by decide)

theorem assumedVersion_metBy_nil :
    metBy (List (Nat × Nat × Bool × Nat) → Nat → Nat → Bool → Nat → Nat)
      [false, false, false, false] = [] := rfl

@[expose] def assumedVersionPair :
    Pair (List (Nat × Nat × Bool × Nat) → Nat → Nat → Bool → Nat → Nat) :=
  Pair.whole assumedVersionRecord
    ⟨"resolves exact 7-digit tick matches first, falls back to ms-aligned buckets only when ticks mod 10000 = 0, else mismatchVer"
      , fun f => ∀ h v t d m, AssumedVersionSpec h v t d m (f h v t d m)⟩

theorem assumedVersion_oPair : OPair assumedVersionPair (fun _ => True) := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice
    (fun p : List (Nat × Nat × Bool × Nat) × Nat × Nat × Bool × Nat =>
      assumedVersionSpec_exists p.1 p.2.1 p.2.2.1 p.2.2.2.1 p.2.2.2.2)
  exact oPair_of ⟨PUnit.unit, trivial⟩ fun _ _ =>
    ⟨fun h v t d m => f (h, v, t, d, m), trivial, fun _ h v t d m => hf (h, v, t, d, m)⟩

theorem assumedVersion_witnessVerdicts :
    WitnessVerdicts assumedVersionPair
      [false, false, false, false, false, false, false, false, false, false, false,
       false, false, false, false, false, false] := by
  refine ⟨fun h => ?_, fun h => ?_,
    fun h => ?_, fun h => ?_, fun h => ?_, fun h => ?_, fun h => ?_,
    fun ⟨w, heq, hm⟩ => ?_, fun ⟨w, heq, hm⟩ => ?_, fun ⟨w, heq, hm⟩ => ?_, fun ⟨w, heq, hm⟩ => ?_,
    fun h => ?_, fun h => ?_, fun h => ?_, fun h => ?_, fun h => ?_, fun h => ?_,
    trivial⟩
  · have h1 := assumedVersion_eval_empty
      (h (fun _ _ _ _ _ => 0) PUnit.unit trivial fun _ hd => nomatch hd) 0 0 false 1
    exact absurd h1 (by decide)
  · obtain ⟨w, ⟨v, rfl⟩, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have h0 := assumedVersion_eval_empty hspec 0 0 false 0
    have h1 := assumedVersion_eval_empty hspec 0 0 false 1
    exact absurd (h0.symm.trans h1) (by decide)
  · obtain ⟨w, hb, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have h1 := assumedVersion_eval_match hspec
    have h2 := assumedVersion_eval_empty hspec 1 10000 false 99
    have heq : w [(1, 10000, false, 7)] 1 10000 false 99 = w [] 1 10000 false 99 := by
      have := hb ([((1 : Nat), (10000 : Nat), false, (7 : Nat))]) []
      exact congrFun (congrFun (congrFun (congrFun this (1 : Nat)) (10000 : Nat)) false) (99 : Nat)
    omega
  · obtain ⟨w, hb, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have h1 := assumedVersion_eval_match hspec
    have h2 := assumedVersion_eval_miss_val hspec
    have heq : w [(1, 10000, false, 7)] 1 10000 false 99 = w [(1, 10000, false, 7)] 2 10000 false 99 := by
      have := hb ([((1 : Nat), (10000 : Nat), false, (7 : Nat))]) (1 : Nat) (2 : Nat)
      exact congrFun (congrFun (congrFun this (10000 : Nat)) false) (99 : Nat)
    omega
  · obtain ⟨w, hb, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have h1 := assumedVersion_eval_match hspec
    have h2 := assumedVersion_eval_miss_ticks hspec
    have heq : w [(1, 10000, false, 7)] 1 10000 false 99 = w [(1, 10000, false, 7)] 1 20000 false 99 := by
      have := hb ([((1 : Nat), (10000 : Nat), false, (7 : Nat))]) (1 : Nat) (10000 : Nat) (20000 : Nat)
      exact congrFun (congrFun this false) (99 : Nat)
    omega
  · obtain ⟨w, hb, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have h1 := assumedVersion_eval_match hspec
    have h2 := assumedVersion_eval_miss_del hspec
    have heq : w [(1, 10000, false, 7)] 1 10000 false 99 = w [(1, 10000, false, 7)] 1 10000 true 99 :=
      congrFun (hb ([((1 : Nat), (10000 : Nat), false, (7 : Nat))]) (1 : Nat) (10000 : Nat) false true) (99 : Nat)
    omega
  · obtain ⟨w, hb, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have h0 := assumedVersion_eval_empty hspec 0 0 false 0
    have h1 := assumedVersion_eval_empty hspec 0 0 false 1
    have heq : w [] 0 0 false 0 = w [] 0 0 false 1 := hb [] (0 : Nat) (0 : Nat) false (0 : Nat) (1 : Nat)
    omega
  · subst heq
    have h1 := assumedVersion_eval_empty (hm PUnit.unit trivial fun _ hd => nomatch hd) 0 0 false 1
    exact absurd h1 (by decide)
  · subst heq
    have h1 := assumedVersion_eval_empty (hm PUnit.unit trivial fun _ hd => nomatch hd) 0 0 false 1
    exact absurd h1 (by decide)
  · subst heq
    have h1 := assumedVersion_eval_empty (hm PUnit.unit trivial fun _ hd => nomatch hd) 0 0 false 1
    exact absurd h1 (by decide)
  · subst heq
    have h1 := assumedVersion_eval_match (hm PUnit.unit trivial fun _ hd => nomatch hd)
    exact absurd h1 (by decide)
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have h0 := assumedVersion_eval_empty hspec 0 0 false 0
    have h1 := assumedVersion_eval_empty hspec 0 0 false 1
    have heq : w [] 0 0 false 0 = w [] 0 0 false 1 :=
      hk ([], (0 : Nat), (0 : Nat), false, (0 : Nat), ()) ([], (0 : Nat), (0 : Nat), false, (1 : Nat), ()) rfl
    omega
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have h1 := assumedVersion_eval_match hspec
    have h2 := assumedVersion_eval_miss_hist hspec
    have heq : w [(1, 10000, false, 7)] 1 10000 false 99 = w [(2, 10000, false, 7)] 1 10000 false 99 :=
      hk ([((1 : Nat), (10000 : Nat), false, (7 : Nat))], (1 : Nat), (10000 : Nat), false, (99 : Nat), ())
        ([((2 : Nat), (10000 : Nat), false, (7 : Nat))], (1 : Nat), (10000 : Nat), false, (99 : Nat), ()) rfl
    omega
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have h0 := assumedVersion_eval_empty hspec 0 0 false 0
    have h1 := assumedVersion_eval_empty hspec 0 0 false 1
    have heq : w [] 0 0 false 0 = w [] 0 0 false 1 :=
      hk ([], (0 : Nat), (0 : Nat), false, (0 : Nat), ()) ([], (0 : Nat), (0 : Nat), false, (1 : Nat), ()) rfl
    omega
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have h0 := assumedVersion_eval_empty hspec 0 0 false 0
    have h1 := assumedVersion_eval_empty hspec 0 0 false 1
    have heq : w [] 0 0 false 0 = w [] 0 0 false 1 :=
      hk ([], (0 : Nat), (0 : Nat), false, (0 : Nat), ()) ([], (0 : Nat), (0 : Nat), false, (1 : Nat), ()) rfl
    omega
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have h0 := assumedVersion_eval_empty hspec 0 0 false 0
    have h1 := assumedVersion_eval_empty hspec 0 0 false 1
    have heq : w [] 0 0 false 0 = w [] 0 0 false 1 :=
      hk ([], (0 : Nat), (0 : Nat), false, (0 : Nat), ()) ([], (0 : Nat), (0 : Nat), false, (1 : Nat), ()) rfl
    omega
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have h1 := assumedVersion_eval_match hspec
    have h2 := assumedVersion_eval_empty hspec 1 10000 false 99
    have heq : w [(1, 10000, false, 7)] 1 10000 false 99 = w [] 1 10000 false 99 :=
      hk ([((1 : Nat), (10000 : Nat), false, (7 : Nat))], (1 : Nat), (10000 : Nat), false, (99 : Nat), ())
        ([], (1 : Nat), (10000 : Nat), false, (99 : Nat), ()) rfl
    omega

private theorem tlcOutcomeSpec_exists (e : Option String) (r : Int) (o : String) :
    ∃ ok : Bool, TlcOutcomeSpec e r o ok := by
  by_cases h : HealthyTlcOutcome e r o
  · exact ⟨true, by simp [TlcOutcomeSpec, h]⟩
  · exact ⟨false, by simp [TlcOutcomeSpec, h]⟩

theorem tlcOutcome_o2Run : O2Run tlcOutcomeRecord := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice
    (fun p : Option String × Int × String => tlcOutcomeSpec_exists p.1 p.2.1 p.2.2)
  exact o2Run_of_meets (tlcOutcome_meets_iff.mpr fun e r o => hf (e, r, o))

theorem tlcOutcome_o2 : O2 tlcOutcomeRecord := by
  refine (o2_correct _).mpr ⟨⟨fun _ _ _ => false, fun _ h => nomatch h⟩, ?_⟩
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · exact ⟨(none, 0, sampleTlcPassOut, true), by simp [TlcOutcomeSpec, sampleTlcPass_healthy]⟩
  · exact nomatch hp

theorem tlcOutcome_o3 : O3 tlcOutcomeRecord := by
  refine (o3_correct _).mpr ?_
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · refine ⟨fun _ _ _ => false, fun h => ?_⟩
    exact Bool.false_ne_true ((h none 0 sampleTlcPassOut).mpr sampleTlcPass_healthy)
  · exact nomatch hp

theorem tlcOutcome_o4 : O4 tlcOutcomeRecord := o4_function tlcOutcomeRecord rfl

theorem tlcOutcome_o5_eq : O5 tlcOutcomeRecord .eq := by
  refine (o5_correct _ _).mpr fun u v hu hv => ?_
  have hu' := tlcOutcome_meets_iff.mp ⟨hu.1, hu.2⟩
  have hv' := tlcOutcome_meets_iff.mp ⟨hv.1, hv.2⟩
  funext e r o
  exact Bool.eq_iff_iff.mpr ((hu' e r o).trans (hv' e r o).symm)

private theorem tlcOutcome_not_blind0 {f : Option String → Int → String → Bool}
    (hb : ∀ e₁ e₂ r o, f e₁ r o = f e₂ r o) (h : ∀ e r o, TlcOutcomeSpec e r o (f e r o)) : False := by
  have ht : f none 0 sampleTlcPassOut = true := (h none 0 sampleTlcPassOut).mpr sampleTlcPass_healthy
  have hf : f (some "Deadlock") 0 sampleTlcPassOut = true :=
    (hb (some "Deadlock") none 0 sampleTlcPassOut).trans ht
  exact sampleTlcDeadlock_badExp ((h (some "Deadlock") 0 sampleTlcPassOut).mp hf)

private theorem tlcOutcome_not_blind1 {f : Option String → Int → String → Bool}
    (hb : ∀ e r₁ r₂ o, f e r₁ o = f e r₂ o) (h : ∀ e r o, TlcOutcomeSpec e r o (f e r o)) : False := by
  have ht : f none 0 sampleTlcPassOut = true := (h none 0 sampleTlcPassOut).mpr sampleTlcPass_healthy
  have hf : f none 1 sampleTlcPassOut = true := (hb none 1 0 sampleTlcPassOut).trans ht
  exact sampleTlcPass_badRc ((h none 1 sampleTlcPassOut).mp hf)

private theorem tlcOutcome_not_blind2 {f : Option String → Int → String → Bool}
    (hb : ∀ e r o₁ o₂, f e r o₁ = f e r o₂) (h : ∀ e r o, TlcOutcomeSpec e r o (f e r o)) : False := by
  have ht : f none 0 sampleTlcPassOut = true := (h none 0 sampleTlcPassOut).mpr sampleTlcPass_healthy
  have hf : f none 0 "" = true := (hb none 0 "" sampleTlcPassOut).trans ht
  exact sampleTlcPass_badOut ((h none 0 "").mp hf)

theorem tlcOutcome_verdicts : Verdicts tlcOutcomeRecord [false, false] := by
  refine ⟨fun h => ?_, fun h => ?_, trivial⟩
  · exact tlcOutcome_not_blind2 (fun _ _ _ _ => rfl) (tlcOutcome_meets_iff.mp h)
  · exact tlcOutcome_not_blind2 (fun _ _ _ _ => rfl) (tlcOutcome_meets_iff.mp h)

theorem tlcOutcome_metBy_nil : metBy (Option String → Int → String → Bool) [false, false] = [] := rfl

@[expose] def tlcOutcomePair : Pair (Option String → Int → String → Bool) :=
  Pair.whole tlcOutcomeRecord ⟨"accepts a TLC run iff exit code and output match the exact expected pass or failure predicate"
    , fun f => ∀ exp rc out, TlcOutcomeSpec exp rc out (f exp rc out)⟩

theorem tlcOutcome_oPair : OPair tlcOutcomePair (fun _ => True) := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice
    (fun p : Option String × Int × String => tlcOutcomeSpec_exists p.1 p.2.1 p.2.2)
  exact oPair_of ⟨PUnit.unit, trivial⟩ fun _ _ =>
    ⟨fun e r o => f (e, r, o), trivial, fun _ e r o => hf (e, r, o)⟩

theorem tlcOutcome_witnessVerdicts :
    WitnessVerdicts tlcOutcomePair
      [false, false, false, false, false, false, false, false, false, false] := by
  refine ⟨fun h => ?_, fun h => ?_,
    fun h => ?_, fun h => ?_, fun h => ?_,
    fun ⟨w, heq, hm⟩ => ?_, fun ⟨w, heq, hm⟩ => ?_,
    fun h => ?_, fun h => ?_, fun h => ?_,
    trivial⟩
  · exact tlcOutcome_not_blind2 (fun _ _ _ _ => rfl)
      (h (fun _ _ _ => false) PUnit.unit trivial fun _ hd => nomatch hd)
  · obtain ⟨w, ⟨v, rfl⟩, hp⟩ := h PUnit.unit trivial
    exact tlcOutcome_not_blind2 (fun _ _ _ _ => rfl) (hp fun _ hd => nomatch hd)
  · obtain ⟨w, hb, hp⟩ := h PUnit.unit trivial
    exact tlcOutcome_not_blind0 (fun e₁ e₂ r o => congrFun (congrFun (hb e₁ e₂) r) o)
      (hp fun _ hd => nomatch hd)
  · obtain ⟨w, hb, hp⟩ := h PUnit.unit trivial
    exact tlcOutcome_not_blind1 (fun e r₁ r₂ o => congrFun (hb e r₁ r₂) o)
      (hp fun _ hd => nomatch hd)
  · obtain ⟨w, hb, hp⟩ := h PUnit.unit trivial
    exact tlcOutcome_not_blind2 hb (hp fun _ hd => nomatch hd)
  · subst heq
    exact tlcOutcome_not_blind2 (fun _ _ _ _ => rfl) (hm PUnit.unit trivial fun _ hd => nomatch hd)
  · subst heq
    exact tlcOutcome_not_blind2 (fun _ _ _ _ => rfl) (hm PUnit.unit trivial fun _ hd => nomatch hd)
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have heq : w none 0 sampleTlcPassOut = w none 0 "" :=
      hk (none, (0 : Int), sampleTlcPassOut, ()) (none, (0 : Int), "", ()) rfl
    have ht : w none 0 sampleTlcPassOut = true := (hspec none 0 sampleTlcPassOut).mpr sampleTlcPass_healthy
    exact sampleTlcPass_badOut ((hspec none 0 "").mp (heq.symm.trans ht))
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have heq : w none 0 sampleTlcPassOut = w none 0 "" :=
      hk (none, (0 : Int), sampleTlcPassOut, ()) (none, (0 : Int), "", ()) rfl
    have ht : w none 0 sampleTlcPassOut = true := (hspec none 0 sampleTlcPassOut).mpr sampleTlcPass_healthy
    exact sampleTlcPass_badOut ((hspec none 0 "").mp (heq.symm.trans ht))
  · obtain ⟨w, hk, hp⟩ := h PUnit.unit trivial
    have hspec := hp fun _ hd => nomatch hd
    have heq : w none 0 sampleTlcPassOut = w none 1 sampleTlcPassOut :=
      hk (none, (0 : Int), sampleTlcPassOut, ()) (none, (1 : Int), sampleTlcPassOut, ()) rfl
    have ht : w none 0 sampleTlcPassOut = true := (hspec none 0 sampleTlcPassOut).mpr sampleTlcPass_healthy
    exact sampleTlcPass_badRc ((hspec none 1 sampleTlcPassOut).mp (heq.symm.trans ht))

theorem tlcOutcome_healthy_owed :
    ∀ f, tlcOutcomeRecord.Meets f → ∀ e r o, HealthyTlcOutcome e r o → f e r o = true := by
  intro f hf e r o h
  exact (tlcOutcome_meets_iff.mp hf e r o).mpr h

theorem tlcOutcome_healthy_model_pos :
    ∃ f e r o, tlcOutcomeRecord.Meets f ∧ HealthyTlcOutcome e r o ∧ f e r o = true := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice
    (fun p : Option String × Int × String => tlcOutcomeSpec_exists p.1 p.2.1 p.2.2)
  have hmeets := tlcOutcome_meets_iff.mpr fun e r o => hf (e, r, o)
  exact ⟨fun e r o => f (e, r, o), none, 0, sampleTlcPassOut, hmeets, sampleTlcPass_healthy,
    tlcOutcome_healthy_owed _ hmeets none 0 sampleTlcPassOut sampleTlcPass_healthy⟩

theorem tlcOutcome_healthy_model_neg :
    ∃ (f : Option String → Int → String → Bool) (e : Option String) (r : Int) (o : String),
      f e r o = false :=
  ⟨fun _ _ _ => false, none, 0, sampleTlcPassOut, rfl⟩

theorem tlcOutcome_exists_unhealthy : ∃ e r o, ¬ HealthyTlcOutcome e r o :=
  ⟨none, 1, sampleTlcPassOut, sampleTlcPass_badRc⟩

theorem tlcOutcome_refusal_implies_unhealthy :
    ∀ f, tlcOutcomeRecord.Meets f → ∀ e r o, f e r o = false → ¬ HealthyTlcOutcome e r o := by
  intro f hf e r o hfalse hhealthy
  exact Bool.false_ne_true (hfalse.symm.trans (tlcOutcome_healthy_owed f hf e r o hhealthy))

theorem tlcOutcome_extraRefusal_attack :
    ∃ w d : Option String → Int → String → Bool,
      tlcOutcomeRecord.Meets w ∧
      (∀ e r o, (e, r, o) ≠ (none, 0, sampleTlcPassOut) → d e r o = w e r o) ∧
      d none 0 sampleTlcPassOut = false ∧
      ¬ tlcOutcomeRecord.Meets d := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice
    (fun p : Option String × Int × String => tlcOutcomeSpec_exists p.1 p.2.1 p.2.2)
  let w : Option String → Int → String → Bool := fun e r o => f (e, r, o)
  have hmeets : tlcOutcomeRecord.Meets w := tlcOutcome_meets_iff.mpr fun e r o => hf (e, r, o)
  let d : Option String → Int → String → Bool := fun e r o =>
    if (e == none && r == 0 && o == sampleTlcPassOut) then false else w e r o
  refine ⟨w, d, hmeets, fun e r o hne => ?_, by simp [d], fun hd => ?_⟩
  · have hcond : (e == none && r == 0 && o == sampleTlcPassOut) = false := by
      cases he : e == none with
      | false => simp
      | true =>
        cases hr : r == 0 with
        | false => simp
        | true =>
          cases ho : o == sampleTlcPassOut with
          | false => simp
          | true =>
            have he' : e = none := beq_iff_eq.mp he
            have hr' : r = 0 := beq_iff_eq.mp hr
            have ho' : o = sampleTlcPassOut := beq_iff_eq.mp ho
            exact absurd (by rw [he', hr', ho']) hne
    dsimp only [d]
    rw [hcond]
    rfl
  · exact tlcOutcome_refusal_implies_unhealthy d hd none 0 sampleTlcPassOut (by simp [d]) sampleTlcPass_healthy

theorem tlcOutcome_alwaysRefuse_attack :
    ∃ w : Option String → Int → String → Bool,
      tlcOutcomeRecord.Meets w ∧ ¬ tlcOutcomeRecord.Meets (fun _ _ _ => false) := by
  obtain ⟨f, hf⟩ := Classical.axiomOfChoice
    (fun p : Option String × Int × String => tlcOutcomeSpec_exists p.1 p.2.1 p.2.2)
  exact ⟨fun e r o => f (e, r, o), tlcOutcome_meets_iff.mpr fun e r o => hf (e, r, o), fun h =>
    tlcOutcome_not_blind2 (fun _ _ _ _ => rfl) (tlcOutcome_meets_iff.mp h)⟩

end RxDBVerifySpecification.Adequacy
