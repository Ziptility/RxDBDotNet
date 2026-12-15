module

public import LeanIntent.Execution
public import RxDBVerifyCore
public import RxDBVerifySpecification.Deliverables

public section

namespace RxDBVerifySpecification.Refinement

open LeanIntent RxDBVerifySpecification.Healthy RxDBVerifySpecification.Spec
  RxDBVerifySpecification.Records RxDBVerifySpecification.Deliverables

private theorem core_isLeapYear_eq (y : Nat) :
    RxDBVerifyCore.Iso8601.isLeapYear y = Healthy.isLeapYear y := rfl

private theorem core_daysInMonth_eq (y m : Nat) :
    RxDBVerifyCore.Iso8601.daysInMonth y m = Healthy.daysInMonth y m := by
  unfold RxDBVerifyCore.Iso8601.daysInMonth Healthy.daysInMonth
  match m with
  | 0 | 1 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | _ + 13 => rfl
  | 2 => simp only [core_isLeapYear_eq]; rfl

private theorem core_daysBeforeMonth_eq (y m : Nat) :
    RxDBVerifyCore.Iso8601.daysBeforeMonth y m = Healthy.daysBeforeMonth y m := by
  unfold RxDBVerifyCore.Iso8601.daysBeforeMonth Healthy.daysBeforeMonth
  rw [core_isLeapYear_eq]
  match m with
  | 0 | 1 | 2 | _ + 13 => rfl
  | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 => cases Healthy.isLeapYear y <;> rfl

private theorem core_daysBeforeYear_eq (y : Nat) :
    RxDBVerifyCore.Iso8601.daysBeforeYear y = Healthy.daysBeforeYear y := rfl

private theorem core_maxUtcSeconds_eq :
    RxDBVerifyCore.Iso8601.maxUtcSeconds = Healthy.maxUtcSeconds := rfl

private theorem core_fracTicksGo_nil (acc : Nat) : (r : Nat) →
    RxDBVerifyCore.Iso8601.fracTicksGo acc r [] = acc * 10 ^ r
  | 0 => by simp [RxDBVerifyCore.Iso8601.fracTicksGo]
  | r + 1 => by
    unfold RxDBVerifyCore.Iso8601.fracTicksGo
    rw [core_fracTicksGo_nil (acc * 10) r, Nat.pow_succ, Nat.mul_comm (10 ^ r) 10, ← Nat.mul_assoc]

private theorem core_fracTicksGo_eq (acc : Nat) : (r : Nat) → (ds : List Nat) →
    RxDBVerifyCore.Iso8601.fracTicksGo acc r ds = Healthy.fracTicksGo acc r ds
  | 0, [] => by simp [RxDBVerifyCore.Iso8601.fracTicksGo, Healthy.fracTicksGo]
  | 0, _ :: _ => rfl
  | r + 1, [] => by
    unfold Healthy.fracTicksGo
    exact core_fracTicksGo_nil acc (r + 1)
  | r + 1, d :: ds => by
    unfold RxDBVerifyCore.Iso8601.fracTicksGo Healthy.fracTicksGo
    exact core_fracTicksGo_eq (acc * 10 + d) r ds

private theorem core_fracDigitsToTicks_eq (ds : List Nat) :
    RxDBVerifyCore.Iso8601.fracDigitsToTicks ds = Healthy.fracDigitsToTicks ds :=
  core_fracTicksGo_eq 0 7 ds

private theorem parseDigit_eq_some_iff (c : Char) (d : Nat) :
    RxDBVerifyCore.Iso8601.parseDigit c = some d ↔ d < 10 ∧ c = digitChar d := by
  unfold RxDBVerifyCore.Iso8601.parseDigit
  dsimp only
  constructor
  · intro h
    split at h
    · rename_i hcond
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hcond
      have hd := Option.some.inj h
      subst hd
      have hlt : c.toNat - 48 < 10 := by omega
      refine ⟨hlt, ?_⟩
      have hnat : c.toNat = (digitChar (c.toNat - 48)).toNat := by
        rw [digitChar_toNat hlt]
        omega
      exact (Char.ofNat_toNat c).symm.trans ((congrArg Char.ofNat hnat).trans (Char.ofNat_toNat _))
    · cases h
  · rintro ⟨hlt, rfl⟩
    have hnat := digitChar_toNat hlt
    have hcond : (48 ≤ (digitChar d).toNat && (digitChar d).toNat ≤ 57) = true := by
      simp only [Bool.and_eq_true, decide_eq_true_eq]
      omega
    simp only [hcond, ↓reduceIte, Option.some.injEq]
    omega

private theorem parse2_eq_some_iff (c1 c2 : Char) (v : Nat) :
    RxDBVerifyCore.Iso8601.parse2 c1 c2 = some v ↔
      v < 100 ∧ formatFixedDigits 2 v = [c1, c2] := by
  unfold RxDBVerifyCore.Iso8601.parse2
  constructor
  · intro h
    cases h1 : RxDBVerifyCore.Iso8601.parseDigit c1 with
    | none => simp [h1] at h
    | some d1 =>
      cases h2 : RxDBVerifyCore.Iso8601.parseDigit c2 with
      | none => simp [h1, h2] at h
      | some d2 =>
        simp only [h1, h2, Option.some.injEq] at h
        subst h
        have ⟨hd1, hc1⟩ := (parseDigit_eq_some_iff c1 d1).mp h1
        have ⟨hd2, hc2⟩ := (parseDigit_eq_some_iff c2 d2).mp h2
        refine ⟨by omega, ?_⟩
        simp only [formatFixedDigits, List.nil_append, List.cons_append]
        have hm1 : (d1 * 10 + d2) / 10 % 10 = d1 := by omega
        have hm2 : (d1 * 10 + d2) % 10 = d2 := by omega
        rw [hm1, hm2, ← hc1, ← hc2]
  · rintro ⟨hlt, hfmt⟩
    simp only [formatFixedDigits, List.nil_append, List.cons_append, List.cons.injEq] at hfmt
    have ⟨hc1, hc2, _⟩ := hfmt
    have hd1 : v / 10 % 10 < 10 := Nat.mod_lt _ (by decide)
    have hd2 : v % 10 < 10 := Nat.mod_lt _ (by decide)
    have hp1 := (parseDigit_eq_some_iff c1 (v / 10 % 10)).mpr ⟨hd1, hc1.symm⟩
    have hp2 := (parseDigit_eq_some_iff c2 (v % 10)).mpr ⟨hd2, hc2.symm⟩
    rw [hp1, hp2]
    exact congrArg some (by omega)

private theorem parse4_eq_some_iff (c1 c2 c3 c4 : Char) (v : Nat) :
    RxDBVerifyCore.Iso8601.parse4 c1 c2 c3 c4 = some v ↔
      v < 10000 ∧ formatFixedDigits 4 v = [c1, c2, c3, c4] := by
  unfold RxDBVerifyCore.Iso8601.parse4
  constructor
  · intro h
    cases h1 : RxDBVerifyCore.Iso8601.parseDigit c1 with
    | none => simp [h1] at h
    | some d1 =>
      cases h2 : RxDBVerifyCore.Iso8601.parseDigit c2 with
      | none => simp [h1, h2] at h
      | some d2 =>
        cases h3 : RxDBVerifyCore.Iso8601.parseDigit c3 with
        | none => simp [h1, h2, h3] at h
        | some d3 =>
          cases h4 : RxDBVerifyCore.Iso8601.parseDigit c4 with
          | none => simp [h1, h2, h3, h4] at h
          | some d4 =>
            simp only [h1, h2, h3, h4, Option.some.injEq] at h
            subst h
            have ⟨hd1, hc1⟩ := (parseDigit_eq_some_iff c1 d1).mp h1
            have ⟨hd2, hc2⟩ := (parseDigit_eq_some_iff c2 d2).mp h2
            have ⟨hd3, hc3⟩ := (parseDigit_eq_some_iff c3 d3).mp h3
            have ⟨hd4, hc4⟩ := (parseDigit_eq_some_iff c4 d4).mp h4
            refine ⟨by omega, ?_⟩
            simp only [formatFixedDigits, List.nil_append, List.cons_append]
            have hm1 : (d1 * 1000 + d2 * 100 + d3 * 10 + d4) / 10 / 10 / 10 % 10 = d1 := by omega
            have hm2 : (d1 * 1000 + d2 * 100 + d3 * 10 + d4) / 10 / 10 % 10 = d2 := by omega
            have hm3 : (d1 * 1000 + d2 * 100 + d3 * 10 + d4) / 10 % 10 = d3 := by omega
            have hm4 : (d1 * 1000 + d2 * 100 + d3 * 10 + d4) % 10 = d4 := by omega
            rw [hm1, hm2, hm3, hm4, ← hc1, ← hc2, ← hc3, ← hc4]
  · rintro ⟨hlt, hfmt⟩
    simp only [formatFixedDigits, List.nil_append, List.cons_append, List.cons.injEq] at hfmt
    have ⟨hc1, hc2, hc3, hc4, _⟩ := hfmt
    have hd1 : v / 10 / 10 / 10 % 10 < 10 := Nat.mod_lt _ (by decide)
    have hd2 : v / 10 / 10 % 10 < 10 := Nat.mod_lt _ (by decide)
    have hd3 : v / 10 % 10 < 10 := Nat.mod_lt _ (by decide)
    have hd4 : v % 10 < 10 := Nat.mod_lt _ (by decide)
    have hp1 := (parseDigit_eq_some_iff c1 (v / 10 / 10 / 10 % 10)).mpr ⟨hd1, hc1.symm⟩
    have hp2 := (parseDigit_eq_some_iff c2 (v / 10 / 10 % 10)).mpr ⟨hd2, hc2.symm⟩
    have hp3 := (parseDigit_eq_some_iff c3 (v / 10 % 10)).mpr ⟨hd3, hc3.symm⟩
    have hp4 := (parseDigit_eq_some_iff c4 (v % 10)).mpr ⟨hd4, hc4.symm⟩
    rw [hp1, hp2, hp3, hp4]
    exact congrArg some (by omega)

private theorem takeDigits_sound (cs : List Char) :
    (RxDBVerifyCore.Iso8601.takeDigits cs).1.map digitChar ++
      (RxDBVerifyCore.Iso8601.takeDigits cs).2 = cs ∧
    (∀ d ∈ (RxDBVerifyCore.Iso8601.takeDigits cs).1, d < 10) ∧
    (∀ c, (RxDBVerifyCore.Iso8601.takeDigits cs).2.head? = some c →
      RxDBVerifyCore.Iso8601.parseDigit c = none) := by
  induction cs with
  | nil => exact ⟨rfl, (fun _ h => nomatch h), fun _ h => nomatch h⟩
  | cons c cs ih =>
    unfold RxDBVerifyCore.Iso8601.takeDigits
    cases hd : RxDBVerifyCore.Iso8601.parseDigit c with
    | none =>
      refine ⟨rfl, (fun _ h => nomatch h), fun c' hc' => ?_⟩
      have heq := Option.some.inj hc'
      subst heq
      exact hd
    | some d =>
      have ⟨hdLt, hcEq⟩ := (parseDigit_eq_some_iff c d).mp hd
      refine ⟨?_, ?_, ih.2.2⟩
      · simp only [List.map_cons, List.cons_append, List.cons.injEq]
        exact ⟨hcEq.symm, ih.1⟩
      · intro x hx
        rcases List.mem_cons.mp hx with rfl | hx'
        · exact hdLt
        · exact ih.2.1 x hx'

private theorem takeDigits_append {ds : List Nat} {rest : List Char}
    (hd : ∀ d ∈ ds, d < 10)
    (hr : ∀ c, rest.head? = some c → RxDBVerifyCore.Iso8601.parseDigit c = none) :
    RxDBVerifyCore.Iso8601.takeDigits (ds.map digitChar ++ rest) = (ds, rest) := by
  induction ds with
  | nil =>
    cases rest with
    | nil => rfl
    | cons c cs =>
      have hnone := hr c rfl
      simp [RxDBVerifyCore.Iso8601.takeDigits, hnone]
  | cons d ds ih =>
    have hd0 : d < 10 := hd d List.mem_cons_self
    have hp := (parseDigit_eq_some_iff (digitChar d) d).mpr ⟨hd0, rfl⟩
    have ih' := ih (fun x hx => hd x (List.mem_cons_of_mem d hx))
    simp only [List.map_cons, List.cons_append, RxDBVerifyCore.Iso8601.takeDigits, hp, ih']

private theorem parseOffsetSeconds_eq_some_iff (cs : List Char) (offSec : Int) :
    RxDBVerifyCore.Iso8601.parseOffsetSeconds cs = some offSec ↔
      ∃ off : IsoOffset, off.valid ∧ off.formatChars = cs ∧ off.offsetSeconds = offSec := by
  constructor
  · intro h
    unfold RxDBVerifyCore.Iso8601.parseOffsetSeconds at h
    split at h
    · have heq := Option.some.inj h
      exact ⟨.utc true, trivial, rfl, heq⟩
    · have heq := Option.some.inj h
      exact ⟨.utc false, trivial, rfl, heq⟩
    · rename_i h1 h2 m1 m2
      cases hp1 : RxDBVerifyCore.Iso8601.parse2 h1 h2 with
      | none => simp [hp1] at h
      | some hh =>
        cases hp2 : RxDBVerifyCore.Iso8601.parse2 m1 m2 with
        | none => simp [hp1, hp2] at h
        | some mm =>
          simp only [hp1, hp2] at h
          split at h
          · rename_i hcond
            have heq := Option.some.inj h
            have ⟨_, hf1⟩ := (parse2_eq_some_iff h1 h2 hh).mp hp1
            have ⟨_, hf2⟩ := (parse2_eq_some_iff m1 m2 mm).mp hp2
            simp only [Bool.and_eq_true, Bool.or_eq_true, decide_eq_true_eq, beq_iff_eq] at hcond
            refine ⟨.signed true hh mm, hcond, ?_, heq⟩
            simp only [IsoOffset.formatChars, ↓reduceIte, hf1, hf2]
            rfl
          · cases h
    · rename_i h1 h2 m1 m2
      cases hp1 : RxDBVerifyCore.Iso8601.parse2 h1 h2 with
      | none => simp [hp1] at h
      | some hh =>
        cases hp2 : RxDBVerifyCore.Iso8601.parse2 m1 m2 with
        | none => simp [hp1, hp2] at h
        | some mm =>
          simp only [hp1, hp2] at h
          split at h
          · rename_i hcond
            have heq := Option.some.inj h
            have ⟨_, hf1⟩ := (parse2_eq_some_iff h1 h2 hh).mp hp1
            have ⟨_, hf2⟩ := (parse2_eq_some_iff m1 m2 mm).mp hp2
            simp only [Bool.and_eq_true, Bool.or_eq_true, decide_eq_true_eq, beq_iff_eq] at hcond
            refine ⟨.signed false hh mm, hcond, ?_, heq⟩
            simp only [IsoOffset.formatChars, Bool.false_eq_true, ↓reduceIte, hf1, hf2]
            rfl
          · cases h
    · cases h
  · rintro ⟨off, hval, rfl, rfl⟩
    cases off with
    | utc u =>
      cases u <;> rfl
    | signed pos hh mm =>
      have hhLt : hh < 100 := by rcases hval.2 with h1 | ⟨h1, _⟩ <;> omega
      have mmLt : mm < 100 := by have := hval.1; omega
      have hf1 : ∃ c1 c2, formatFixedDigits 2 hh = [c1, c2] := by
        refine ⟨digitChar (hh / 10 % 10), digitChar (hh % 10), ?_⟩
        simp [formatFixedDigits]
      have hf2 : ∃ c1 c2, formatFixedDigits 2 mm = [c1, c2] := by
        refine ⟨digitChar (mm / 10 % 10), digitChar (mm % 10), ?_⟩
        simp [formatFixedDigits]
      obtain ⟨h1, h2, hhEq⟩ := hf1
      obtain ⟨m1, m2, hmEq⟩ := hf2
      have hp1 := (parse2_eq_some_iff h1 h2 hh).mpr ⟨hhLt, hhEq⟩
      have hp2 := (parse2_eq_some_iff m1 m2 mm).mpr ⟨mmLt, hmEq⟩
      have hcond : (mm < 60 && (hh < 14 || (hh == 14 && mm == 0))) = true := by
        simp only [Bool.and_eq_true, Bool.or_eq_true, decide_eq_true_eq, beq_iff_eq]
        exact hval
      cases pos <;> simp only [IsoOffset.formatChars, IsoOffset.offsetSeconds, Bool.false_eq_true,
        ↓reduceIte, hhEq, hmEq, List.cons_append, List.nil_append,
        RxDBVerifyCore.Iso8601.parseOffsetSeconds, hp1, hp2, hcond]

private theorem offset_head_not_digit (off : IsoOffset) :
    ∀ c, off.formatChars.head? = some c → RxDBVerifyCore.Iso8601.parseDigit c = none := by
  intro c hc
  obtain ⟨c', hc', hkind⟩ := offsetFormat_head off
  rw [hc'] at hc
  have heq := Option.some.inj hc
  subst heq
  rcases hkind with rfl | rfl | rfl | rfl <;> decide

private theorem offset_head_ne_dot (off : IsoOffset) :
    off.formatChars.head? ≠ some '.' := by
  obtain ⟨c', hc', hkind⟩ := offsetFormat_head off
  rw [hc']
  intro heq
  have hc := Option.some.inj heq
  subst hc
  rcases hkind with h | h | h | h <;> cases h

private theorem parseFracAndOffset_eq_some_iff (cs : List Char) (ds : List Nat) (offSec : Int) :
    RxDBVerifyCore.Iso8601.parseFracAndOffset cs = some (ds, offSec) ↔
      ds.length ≤ 7 ∧ (∀ d ∈ ds, d < 10) ∧
      ∃ off : IsoOffset, off.valid ∧
        (match ds with | [] => [] | _ => '.' :: ds.map digitChar) ++ off.formatChars = cs ∧
        off.offsetSeconds = offSec := by
  constructor
  · intro h
    cases cs with
    | nil =>
      simp only [RxDBVerifyCore.Iso8601.parseFracAndOffset] at h
      cases h
    | cons c rest =>
      by_cases hdot : c = '.'
      · subst hdot
        simp only [RxDBVerifyCore.Iso8601.parseFracAndOffset] at h
        split at h
        · rename_i hlen
          simp only [Bool.and_eq_true, decide_eq_true_eq] at hlen
          cases hoff : RxDBVerifyCore.Iso8601.parseOffsetSeconds
              (RxDBVerifyCore.Iso8601.takeDigits rest).2 with
          | none => simp [hoff] at h
          | some os =>
            simp only [hoff, Option.some.injEq, Prod.mk.injEq] at h
            obtain ⟨rfl, rfl⟩ := h
            have htd := takeDigits_sound rest
            obtain ⟨off, hval, hfmt, hsec⟩ := (parseOffsetSeconds_eq_some_iff _ _).mp hoff
            refine ⟨hlen.2, htd.2.1, off, hval, ?_, hsec⟩
            cases hds : (RxDBVerifyCore.Iso8601.takeDigits rest).1 with
            | nil => rw [hds] at hlen; simp at hlen
            | cons d0 ds0 =>
              have hcat := htd.1
              rw [hds, ← hfmt] at hcat
              simpa [List.cons_append] using congrArg ('.' :: ·) hcat
        · cases h
      · unfold RxDBVerifyCore.Iso8601.parseFracAndOffset at h
        split at h
        · rename_i _ heq
          exact absurd (List.cons.inj heq).1 hdot
        · cases hoff : RxDBVerifyCore.Iso8601.parseOffsetSeconds (c :: rest) with
          | none => simp [hoff] at h
          | some os =>
            simp only [hoff, Option.some.injEq, Prod.mk.injEq] at h
            obtain ⟨rfl, rfl⟩ := h
            obtain ⟨off, hval, hfmt, hsec⟩ := (parseOffsetSeconds_eq_some_iff _ _).mp hoff
            exact ⟨by decide, (fun _ hx => nomatch hx), off, hval, hfmt, hsec⟩
  · rintro ⟨hlen, hdig, off, hval, rfl, rfl⟩
    cases ds with
    | nil =>
      simp only [List.nil_append]
      have hne := offset_head_ne_dot off
      have hoff := (parseOffsetSeconds_eq_some_iff off.formatChars off.offsetSeconds).mpr
        ⟨off, hval, rfl, rfl⟩
      cases hcs : off.formatChars with
      | nil =>
        obtain ⟨c, hc, _⟩ := offsetFormat_head off
        rw [hcs] at hc
        cases hc
      | cons c rest =>
        have hcne : c ≠ '.' := fun heq => hne (by rw [hcs, heq]; rfl)
        rw [hcs] at hoff
        unfold RxDBVerifyCore.Iso8601.parseFracAndOffset
        split
        · rename_i hdot
          cases hdot
          exact absurd rfl hcne
        · simp [hoff]
    | cons d0 ds0 =>
      simp only [List.cons_append, RxDBVerifyCore.Iso8601.parseFracAndOffset]
      have htd := takeDigits_append hdig (offset_head_not_digit off)
      have hlen' : ds0.length ≤ 6 := by simp at hlen; omega
      have hoff := (parseOffsetSeconds_eq_some_iff off.formatChars off.offsetSeconds).mpr
        ⟨off, hval, rfl, rfl⟩
      rw [htd]
      simp [hoff, hlen']

theorem parseIso8601UtcTicks_meets :
    iso8601Record.Meets RxDBVerifyCore.Iso8601.parseIso8601UtcTicks := by
  refine ⟨(fun _ h => nomatch h), fun p hp => ?_⟩
  rcases List.mem_cons.mp hp with rfl | hp
  · intro s t
    constructor
    · intro h
      unfold RxDBVerifyCore.Iso8601.parseIso8601UtcTicks at h
      split at h
      · rename_i y1 y2 y3 y4 mo1 mo2 d1 d2 sep h1 h2 mi1 mi2 s1 s2 rest hlist
        split at h
        · cases h
        · rename_i hsep
          simp only [Bool.and_eq_true, bne_iff_ne, not_and, Classical.not_not] at hsep
          have hsepOr : sep = 'T' ∨ sep = 't' := by
            by_cases hT : sep = 'T'
            · exact Or.inl hT
            · exact Or.inr (hsep hT)
          cases hy : RxDBVerifyCore.Iso8601.parse4 y1 y2 y3 y4 with
          | none => simp [hy] at h
          | some year =>
            cases hmo : RxDBVerifyCore.Iso8601.parse2 mo1 mo2 with
            | none => simp [hy, hmo] at h
            | some month =>
              cases hda : RxDBVerifyCore.Iso8601.parse2 d1 d2 with
              | none => simp [hy, hmo, hda] at h
              | some day =>
                cases hhr : RxDBVerifyCore.Iso8601.parse2 h1 h2 with
                | none => simp [hy, hmo, hda, hhr] at h
                | some hour =>
                  cases hmi : RxDBVerifyCore.Iso8601.parse2 mi1 mi2 with
                  | none => simp [hy, hmo, hda, hhr, hmi] at h
                  | some minute =>
                    cases hse : RxDBVerifyCore.Iso8601.parse2 s1 s2 with
                    | none => simp [hy, hmo, hda, hhr, hmi, hse] at h
                    | some second =>
                      cases hfo : RxDBVerifyCore.Iso8601.parseFracAndOffset rest with
                      | none => simp [hy, hmo, hda, hhr, hmi, hse, hfo] at h
                      | some fo =>
                        rcases fo with ⟨frac, offSec⟩
                        simp only [hy, hmo, hda, hhr, hmi, hse, hfo] at h
                        split at h
                        · rename_i hcal
                          split at h
                          · rename_i hrange
                            have htEq := Option.some.inj h
                            simp only [Bool.and_eq_true, decide_eq_true_eq] at hcal hrange
                            have hdayLe : day ≤ Healthy.daysInMonth year month := by
                              rw [← core_daysInMonth_eq]; exact hcal.1.1.1.2
                            have hrange' :
                                let localSec : Int :=
                                  Int.ofNat ((Healthy.daysBeforeYear year + Healthy.daysBeforeMonth year month +
                                    (day - 1)) * 86400 + hour * 3600 + minute * 60 + second)
                                let utcSec : Int := localSec - offSec
                                0 ≤ utcSec ∧ utcSec ≤ Int.ofNat Healthy.maxUtcSeconds := by
                              dsimp only
                              rw [← core_daysBeforeYear_eq, ← core_daysBeforeMonth_eq, ← core_maxUtcSeconds_eq]
                              exact hrange
                            have ⟨_, hyF⟩ := (parse4_eq_some_iff y1 y2 y3 y4 year).mp hy
                            have ⟨_, hmoF⟩ := (parse2_eq_some_iff mo1 mo2 month).mp hmo
                            have ⟨_, hdaF⟩ := (parse2_eq_some_iff d1 d2 day).mp hda
                            have ⟨_, hhrF⟩ := (parse2_eq_some_iff h1 h2 hour).mp hhr
                            have ⟨_, hmiF⟩ := (parse2_eq_some_iff mi1 mi2 minute).mp hmi
                            have ⟨_, hseF⟩ := (parse2_eq_some_iff s1 s2 second).mp hse
                            have ⟨hflen, hfdig, off, hoffV, hfoFmt, hoffSec⟩ :=
                              (parseFracAndOffset_eq_some_iff rest frac offSec).mp hfo
                            let inst : CalendarInstant :=
                              { year := year
                                month := month
                                day := day
                                upperT := decide (sep = 'T')
                                hour := hour
                                minute := minute
                                second := second
                                fracDigits := frac
                                offset := off
                                yearValid := ⟨hcal.1.1.1.1.1.1.1.1, hcal.1.1.1.1.1.1.1.2⟩
                                monthValid := ⟨hcal.1.1.1.1.1.1.2, hcal.1.1.1.1.1.2⟩
                                dayValid := ⟨hcal.1.1.1.1.2, hdayLe⟩
                                hourValid := hcal.1.1.2
                                minuteValid := hcal.1.2
                                secondValid := hcal.2
                                fracLenValid := hflen
                                fracDigitsValid := hfdig
                                offsetValid := hoffV
                                utcInRange := by rw [hoffSec]; exact hrange' }
                            refine ⟨inst, ?_, ?_⟩
                            · have hsepChar : (if inst.upperT then 'T' else 't') = sep := by
                                rcases hsepOr with rfl | rfl <;> rfl
                              have hiY : inst.year = year := rfl
                              have hiMo : inst.month = month := rfl
                              have hiDa : inst.day = day := rfl
                              have hiHr : inst.hour = hour := rfl
                              have hiMi : inst.minute = minute := rfl
                              have hiSe : inst.second = second := rfl
                              have hiFr : inst.fracDigits = frac := rfl
                              have hiOff : inst.offset = off := rfl
                              have hchars : inst.formatChars = s.toList := by
                                unfold CalendarInstant.formatChars
                                rw [hiY, hiMo, hiDa, hiHr, hiMi, hiSe, hiFr, hiOff,
                                  hyF, hmoF, hdaF, hsepChar, hhrF, hmiF, hseF, hlist]
                                simp only [List.cons_append, List.nil_append]
                                exact congrArg (fun x => y1 :: y2 :: y3 :: y4 :: '-' :: mo1 :: mo2 :: '-' ::
                                  d1 :: d2 :: sep :: h1 :: h2 :: ':' :: mi1 :: mi2 :: ':' :: s1 :: s2 :: x)
                                  (by cases frac <;> exact hfoFmt)
                              have hfmt0 : inst.format = String.ofList inst.formatChars := rfl
                              rw [hfmt0, hchars, String.ofList_toList]
                            · have hticks0 : inst.utcTicks =
                                  (Int.ofNat ((Healthy.daysBeforeYear year + Healthy.daysBeforeMonth year month +
                                    (day - 1)) * 86400 + hour * 3600 + minute * 60 + second) -
                                    off.offsetSeconds).toNat * 10000000 + Healthy.fracDigitsToTicks frac := rfl
                              rw [hticks0, hoffSec, ← core_daysBeforeYear_eq, ← core_daysBeforeMonth_eq,
                                ← core_fracDigitsToTicks_eq]
                              exact htEq
                          · cases h
                        · cases h
      · cases h
    · rintro ⟨inst, rfl, rfl⟩
      have hdayLt : inst.day < 100 := by
        have := inst.dayValid.2
        have := daysInMonth_le_31 inst.year inst.month
        omega
      have hyE : ∃ y1 y2 y3 y4, formatFixedDigits 4 inst.year = [y1, y2, y3, y4] :=
        ⟨digitChar (inst.year / 10 / 10 / 10 % 10), digitChar (inst.year / 10 / 10 % 10),
          digitChar (inst.year / 10 % 10), digitChar (inst.year % 10), by simp [formatFixedDigits]⟩
      have hmoE : ∃ c1 c2, formatFixedDigits 2 inst.month = [c1, c2] :=
        ⟨digitChar (inst.month / 10 % 10), digitChar (inst.month % 10), by simp [formatFixedDigits]⟩
      have hdaE : ∃ c1 c2, formatFixedDigits 2 inst.day = [c1, c2] :=
        ⟨digitChar (inst.day / 10 % 10), digitChar (inst.day % 10), by simp [formatFixedDigits]⟩
      have hhrE : ∃ c1 c2, formatFixedDigits 2 inst.hour = [c1, c2] :=
        ⟨digitChar (inst.hour / 10 % 10), digitChar (inst.hour % 10), by simp [formatFixedDigits]⟩
      have hmiE : ∃ c1 c2, formatFixedDigits 2 inst.minute = [c1, c2] :=
        ⟨digitChar (inst.minute / 10 % 10), digitChar (inst.minute % 10), by simp [formatFixedDigits]⟩
      have hseE : ∃ c1 c2, formatFixedDigits 2 inst.second = [c1, c2] :=
        ⟨digitChar (inst.second / 10 % 10), digitChar (inst.second % 10), by simp [formatFixedDigits]⟩
      obtain ⟨y1, y2, y3, y4, hyF⟩ := hyE
      obtain ⟨mo1, mo2, hmoF⟩ := hmoE
      obtain ⟨d1, d2, hdaF⟩ := hdaE
      obtain ⟨h1, h2, hhrF⟩ := hhrE
      obtain ⟨mi1, mi2, hmiF⟩ := hmiE
      obtain ⟨s1, s2, hseF⟩ := hseE
      have hpY := (parse4_eq_some_iff y1 y2 y3 y4 inst.year).mpr ⟨by have := inst.yearValid.2; omega, hyF⟩
      have hpMo := (parse2_eq_some_iff mo1 mo2 inst.month).mpr ⟨by have := inst.monthValid.2; omega, hmoF⟩
      have hpDa := (parse2_eq_some_iff d1 d2 inst.day).mpr ⟨hdayLt, hdaF⟩
      have hpHr := (parse2_eq_some_iff h1 h2 inst.hour).mpr ⟨by have := inst.hourValid; omega, hhrF⟩
      have hpMi := (parse2_eq_some_iff mi1 mi2 inst.minute).mpr ⟨by have := inst.minuteValid; omega, hmiF⟩
      have hpSe := (parse2_eq_some_iff s1 s2 inst.second).mpr ⟨by have := inst.secondValid; omega, hseF⟩
      have hpFo := (parseFracAndOffset_eq_some_iff
        ((match inst.fracDigits with | [] => [] | ds => '.' :: ds.map digitChar) ++ inst.offset.formatChars)
        inst.fracDigits inst.offset.offsetSeconds).mpr
        ⟨inst.fracLenValid, inst.fracDigitsValid, inst.offset, inst.offsetValid,
          (by cases inst.fracDigits <;> rfl), rfl⟩
      have hlist : inst.format.toList =
          y1 :: y2 :: y3 :: y4 :: '-' :: mo1 :: mo2 :: '-' :: d1 :: d2 ::
          (if inst.upperT then 'T' else 't') :: h1 :: h2 :: ':' :: mi1 :: mi2 :: ':' :: s1 :: s2 ::
          ((match inst.fracDigits with | [] => [] | ds => '.' :: ds.map digitChar) ++ inst.offset.formatChars) := by
        unfold CalendarInstant.format CalendarInstant.formatChars
        rw [String.toList_ofList, hyF, hmoF, hdaF, hhrF, hmiF, hseF]
        simp only [List.cons_append, List.nil_append]
        cases inst.fracDigits <;> rfl
      have hsepF : ((if inst.upperT then 'T' else 't') != 'T' && (if inst.upperT then 'T' else 't') != 't') = false := by
        cases inst.upperT <;> decide
      have hcalT : (1 ≤ inst.year && inst.year ≤ 9999 && 1 ≤ inst.month && inst.month ≤ 12 &&
          1 ≤ inst.day && inst.day ≤ RxDBVerifyCore.Iso8601.daysInMonth inst.year inst.month &&
          inst.hour < 24 && inst.minute < 60 && inst.second < 60) = true := by
        simp only [Bool.and_eq_true, decide_eq_true_eq, core_daysInMonth_eq]
        exact ⟨⟨⟨⟨⟨⟨⟨⟨inst.yearValid.1, inst.yearValid.2⟩, inst.monthValid.1⟩, inst.monthValid.2⟩,
          inst.dayValid.1⟩, inst.dayValid.2⟩, inst.hourValid⟩, inst.minuteValid⟩, inst.secondValid⟩
      have hrangeT : (0 ≤ Int.ofNat ((RxDBVerifyCore.Iso8601.daysBeforeYear inst.year +
            RxDBVerifyCore.Iso8601.daysBeforeMonth inst.year inst.month + (inst.day - 1)) * 86400 +
            inst.hour * 3600 + inst.minute * 60 + inst.second) - inst.offset.offsetSeconds &&
          Int.ofNat ((RxDBVerifyCore.Iso8601.daysBeforeYear inst.year +
            RxDBVerifyCore.Iso8601.daysBeforeMonth inst.year inst.month + (inst.day - 1)) * 86400 +
            inst.hour * 3600 + inst.minute * 60 + inst.second) - inst.offset.offsetSeconds ≤
            Int.ofNat RxDBVerifyCore.Iso8601.maxUtcSeconds) = true := by
        simp only [Bool.and_eq_true, decide_eq_true_eq, core_daysBeforeYear_eq,
          core_daysBeforeMonth_eq, core_maxUtcSeconds_eq]
        exact inst.utcInRange
      unfold RxDBVerifyCore.Iso8601.parseIso8601UtcTicks
      rw [hlist]
      simp only [hsepF, Bool.false_eq_true, ↓reduceIte, hpY, hpMo, hpDa, hpHr, hpMi, hpSe, hpFo,
        hcalT, hrangeT]
      unfold CalendarInstant.utcTicks CalendarInstant.utcSeconds
      rw [core_daysBeforeYear_eq, core_daysBeforeMonth_eq, core_fracDigitsToTicks_eq]
  · exact nomatch hp

private theorem isValidSeg_iff (seg : List Char) :
    RxDBVerifyCore.CliPath.isValidSeg seg = true ↔ HealthyPathSeg seg := by
  unfold RxDBVerifyCore.CliPath.isValidSeg RxDBVerifyCore.CliPath.isValidSegChar HealthyPathSeg
  simp only [Bool.and_eq_true, Bool.not_eq_true', List.isEmpty_eq_false_iff, bne_iff_ne,
    List.all_eq_true, and_assoc]
  constructor
  · rintro ⟨hne, h1, h2, hall⟩
    refine ⟨hne, h1, h2, fun c hc => ?_⟩
    have := hall c hc
    exact ⟨this.1, this.2.1, this.2.2⟩
  · rintro ⟨hne, h1, h2, hall⟩
    refine ⟨hne, h1, h2, fun c hc => ?_⟩
    have := hall c hc
    exact ⟨this.1, this.2.1, this.2.2⟩

private theorem splitSlashChars_ne_nil (cs : List Char) :
    RxDBVerifyCore.CliPath.splitSlashChars cs ≠ [] := by
  cases cs with
  | nil => simp [RxDBVerifyCore.CliPath.splitSlashChars]
  | cons c cs =>
    unfold RxDBVerifyCore.CliPath.splitSlashChars
    split
    · simp
    · cases RxDBVerifyCore.CliPath.splitSlashChars cs <;> simp

private theorem joinSlash_splitSlashChars (cs : List Char) :
    joinSlash (RxDBVerifyCore.CliPath.splitSlashChars cs) = cs := by
  induction cs with
  | nil => rfl
  | cons c cs ih =>
    unfold RxDBVerifyCore.CliPath.splitSlashChars
    by_cases hc : c = '/'
    · subst hc
      simp only [beq_self_eq_true, ↓reduceIte]
      cases hsp : RxDBVerifyCore.CliPath.splitSlashChars cs with
      | nil => exact absurd hsp (splitSlashChars_ne_nil cs)
      | cons seg rest =>
        rw [hsp] at ih
        simp only [joinSlash, List.nil_append, ih]
    · have hne : (c == '/') = false := beq_false_of_ne hc
      simp only [hne, Bool.false_eq_true, ↓reduceIte]
      cases hsp : RxDBVerifyCore.CliPath.splitSlashChars cs with
      | nil => exact absurd hsp (splitSlashChars_ne_nil cs)
      | cons seg rest =>
        rw [hsp] at ih
        cases rest with
        | nil =>
          simp only [joinSlash] at ih ⊢
          rw [ih]
        | cons seg2 rest2 =>
          simp only [joinSlash, List.cons_append] at ih ⊢
          rw [ih]

private theorem splitSlashChars_append_slash (seg : List Char) (rest : List Char)
    (hno : ∀ c ∈ seg, c ≠ '/') :
    RxDBVerifyCore.CliPath.splitSlashChars (seg ++ '/' :: rest) =
      seg :: RxDBVerifyCore.CliPath.splitSlashChars rest := by
  induction seg with
  | nil =>
    simp [RxDBVerifyCore.CliPath.splitSlashChars]
  | cons c cs ih =>
    have hne : (c == '/') = false := beq_false_of_ne (hno c List.mem_cons_self)
    have ih' := ih (fun x hx => hno x (List.mem_cons_of_mem c hx))
    simp only [List.cons_append, RxDBVerifyCore.CliPath.splitSlashChars, hne, Bool.false_eq_true,
      ↓reduceIte, ih']

private theorem splitSlashChars_no_slash (seg : List Char) (hno : ∀ c ∈ seg, c ≠ '/') :
    RxDBVerifyCore.CliPath.splitSlashChars seg = [seg] := by
  induction seg with
  | nil => rfl
  | cons c cs ih =>
    have hne : (c == '/') = false := beq_false_of_ne (hno c List.mem_cons_self)
    have ih' := ih (fun x hx => hno x (List.mem_cons_of_mem c hx))
    simp only [RxDBVerifyCore.CliPath.splitSlashChars, hne, Bool.false_eq_true, ↓reduceIte, ih']

private theorem splitSlashChars_joinSlash :
    {segs : List (List Char)} → segs ≠ [] →
    (∀ s ∈ segs, ∀ c ∈ s, c ≠ '/') →
    RxDBVerifyCore.CliPath.splitSlashChars (joinSlash segs) = segs
  | [], hne, _ => absurd rfl hne
  | [seg], _, hall => splitSlashChars_no_slash seg (hall seg List.mem_cons_self)
  | seg :: seg2 :: rest, _, hall => by
    simp only [joinSlash]
    rw [splitSlashChars_append_slash seg _ (hall seg List.mem_cons_self)]
    rw [splitSlashChars_joinSlash (List.cons_ne_nil _ _) (fun s hs => hall s (List.mem_cons_of_mem seg hs))]

private theorem joinSlash_ne_nil {segs : List (List Char)} (hne : segs ≠ [])
    (hall : ∀ s ∈ segs, HealthyPathSeg s) : joinSlash segs ≠ [] := by
  cases segs with
  | nil => exact absurd rfl hne
  | cons seg rest =>
    cases rest with
    | nil => exact (hall seg List.mem_cons_self).1
    | cons _ _ =>
      simp only [joinSlash]
      intro hemp
      exact (hall seg List.mem_cons_self).1 (List.append_eq_nil_iff.mp hemp).1

private theorem joinSlash_head_ne_slash {segs : List (List Char)} (hne : segs ≠ [])
    (hall : ∀ s ∈ segs, HealthyPathSeg s) : (joinSlash segs).head? ≠ some '/' := by
  cases segs with
  | nil => exact absurd rfl hne
  | cons seg rest =>
    have hseg := hall seg List.mem_cons_self
    cases hsegEq : seg with
    | nil => exact absurd hsegEq hseg.1
    | cons c cs =>
      have hc : c ≠ '/' := (hseg.2.2.2 c (by rw [hsegEq]; exact List.mem_cons_self)).1
      cases rest with
      | nil =>
        simp only [joinSlash, List.head?_cons, ne_eq, Option.some.injEq]
        exact hc
      | cons _ _ =>
        simp only [joinSlash, List.cons_append, List.head?_cons, ne_eq, Option.some.injEq]
        exact hc

private theorem getLast?_append_right_ref {α : Type} : (l₁ l₂ : List α) → l₂ ≠ [] →
    (l₁ ++ l₂).getLast? = l₂.getLast?
  | [], _, _ => rfl
  | _ :: xs, l₂, h => by
    have hne : xs ++ l₂ ≠ [] := fun hemp => h (List.append_eq_nil_iff.mp hemp).2
    rw [List.cons_append, List.getLast?_cons_of_ne_nil hne]
    exact getLast?_append_right_ref xs l₂ h

private theorem joinSlash_last_ne_slash_ref :
    {segs : List (List Char)} → segs ≠ [] → (∀ s ∈ segs, HealthyPathSeg s) →
    (joinSlash segs).getLast? ≠ some '/'
  | [], hne, _ => absurd rfl hne
  | [seg], _, hall => by
    intro hlast
    have hmem : '/' ∈ seg := List.mem_of_getLast? hlast
    exact ((hall seg List.mem_cons_self).2.2.2 '/' hmem).1 rfl
  | seg :: seg2 :: rest, _, hall => by
    have hall' : ∀ s ∈ seg2 :: rest, HealthyPathSeg s := fun s hs => hall s (List.mem_cons_of_mem seg hs)
    have hneJ := joinSlash_ne_nil (List.cons_ne_nil _ _) hall'
    have ih := joinSlash_last_ne_slash_ref (List.cons_ne_nil _ _) hall'
    intro hlast
    simp only [joinSlash] at hlast
    rw [getLast?_append_right_ref seg ('/' :: joinSlash (seg2 :: rest)) (List.cons_ne_nil _ _),
      List.getLast?_cons_of_ne_nil hneJ] at hlast
    exact ih hlast

private theorem stripLeadingSlash_decomp (cs : List Char) :
    ∃ isAbs : Bool, cs = (if isAbs then ['/'] else []) ++ RxDBVerifyCore.CliPath.stripLeadingSlash cs := by
  cases cs with
  | nil => exact ⟨false, rfl⟩
  | cons c rest =>
    by_cases hc : c = '/'
    · subst hc
      exact ⟨true, rfl⟩
    · refine ⟨false, ?_⟩
      simp only [Bool.false_eq_true, ↓reduceIte, List.nil_append]
      unfold RxDBVerifyCore.CliPath.stripLeadingSlash
      split
      · rename_i _ heq; exact absurd (List.cons.inj heq).1 hc
      · rfl

private theorem stripTrailingSlash_decomp {allowTrailing : Bool} {cs mid : List Char}
    (h : RxDBVerifyCore.CliPath.stripTrailingSlash allowTrailing cs = some mid) :
    ∃ hasTrail : Bool,
      (hasTrail = true → allowTrailing = true) ∧
      cs = mid ++ (if hasTrail then ['/'] else []) := by
  unfold RxDBVerifyCore.CliPath.stripTrailingSlash at h
  cases hrev : cs.reverse with
  | nil =>
    rw [hrev] at h
    exact ⟨false, (fun hx => nomatch hx), by simp [Option.some.inj h]⟩
  | cons c revRest =>
    rw [hrev] at h
    by_cases hc : c = '/'
    · subst hc
      cases allowTrailing with
      | false => simp at h
      | true =>
        simp only [↓reduceIte, Option.some.injEq] at h
        refine ⟨true, fun _ => rfl, ?_⟩
        have hrev2 := congrArg List.reverse hrev
        simp only [List.reverse_reverse, List.reverse_cons] at hrev2
        rw [hrev2, ← h]
        rfl
    · have hEq : some cs = some mid := by
        split at h
        · rename_i heq; cases heq; exact absurd rfl hc
        · exact h
      exact ⟨false, (fun hx => nomatch hx), by simp [Option.some.inj hEq]⟩

theorem isValidCliPath_meets :
    cliPathRecord.Meets RxDBVerifyCore.CliPath.isValidCliPath := by
  refine ⟨(fun _ h => nomatch h), fun p hp => ?_⟩
  rcases List.mem_cons.mp hp with rfl | hp
  · intro allowTrailing s
    unfold CliPathSpec RxDBVerifyCore.CliPath.isValidCliPath
    constructor
    · intro h
      cases hhead : s.toList.head? with
      | none => simp [hhead] at h
      | some first =>
        cases hlast : s.toList.getLast? with
        | none => simp [hhead, hlast] at h
        | some last =>
          simp only [hhead, hlast] at h
          split at h
          · cases h
          · rename_i hnoSpace
            simp only [Bool.or_eq_true, not_or, Bool.not_eq_true] at hnoSpace
            cases htr : RxDBVerifyCore.CliPath.stripTrailingSlash allowTrailing
                (RxDBVerifyCore.CliPath.stripLeadingSlash s.toList) with
            | none => simp [htr] at h
            | some mid =>
              simp only [htr] at h
              split at h
              · cases h
              · have hmidAll : ∀ seg ∈ RxDBVerifyCore.CliPath.splitSlashChars mid, HealthyPathSeg seg := by
                  intro seg hseg
                  exact (isValidSeg_iff seg).mp (List.all_eq_true.mp h seg hseg)
                obtain ⟨isAbs, hlead⟩ := stripLeadingSlash_decomp s.toList
                obtain ⟨hasTrail, htrAllow, htrail⟩ := stripTrailingSlash_decomp htr
                have hbody : (if isAbs then ['/'] else []) ++ mid ++ (if hasTrail then ['/'] else []) = s.toList := by
                  rw [hlead, htrail, List.append_assoc]
                refine ⟨isAbs, hasTrail, RxDBVerifyCore.CliPath.splitSlashChars mid,
                  htrAllow, splitSlashChars_ne_nil mid, hmidAll, ?_, ?_, ?_⟩
                · rw [joinSlash_splitSlashChars mid, hbody, String.ofList_toList]
                · rw [joinSlash_splitSlashChars mid, hbody]
                  intro c hc
                  rw [hhead] at hc
                  have heq := Option.some.inj hc
                  subst heq
                  exact hnoSpace.1
                · rw [joinSlash_splitSlashChars mid, hbody]
                  intro c hc
                  rw [hlast] at hc
                  have heq := Option.some.inj hc
                  subst heq
                  exact hnoSpace.2
    · rintro ⟨isAbs, hasTrail, segs, htrAllow, hne, hall, hEq, hheadOk, hlastOk⟩
      have hlist : s.toList = (if isAbs then ['/'] else []) ++ joinSlash segs ++
          (if hasTrail then ['/'] else []) := by
        rw [hEq, String.toList_ofList]
      have hneJ := joinSlash_ne_nil hne hall
      have hneBody : s.toList ≠ [] := by
        rw [hlist]
        intro hemp
        exact hneJ (List.append_eq_nil_iff.mp (List.append_eq_nil_iff.mp hemp).1).2
      cases hhead : s.toList.head? with
      | none => exact absurd (List.head?_eq_none_iff.mp hhead) hneBody
      | some first =>
        cases hlast : s.toList.getLast? with
        | none => exact absurd (List.getLast?_eq_none_iff.mp hlast) hneBody
        | some last =>
          have hfSpace : RxDBVerifyCore.CliPath.isAsciiSpace first = false :=
            hheadOk first (by rw [← hlist]; exact hhead)
          have hlSpace : RxDBVerifyCore.CliPath.isAsciiSpace last = false :=
            hlastOk last (by rw [← hlist]; exact hlast)
          have hafterLead : RxDBVerifyCore.CliPath.stripLeadingSlash s.toList =
              joinSlash segs ++ (if hasTrail then ['/'] else []) := by
            rw [hlist]
            cases isAbs with
            | true => simp [RxDBVerifyCore.CliPath.stripLeadingSlash]
            | false =>
              simp only [Bool.false_eq_true, ↓reduceIte, List.nil_append]
              have hnh := joinSlash_head_ne_slash hne hall
              cases hj : joinSlash segs with
              | nil => exact absurd hj hneJ
              | cons c cs =>
                have hcne : c ≠ '/' := fun heq => hnh (by rw [hj, heq]; rfl)
                simp only [List.cons_append]
                unfold RxDBVerifyCore.CliPath.stripLeadingSlash
                split
                · rename_i heq; cases heq; exact absurd rfl hcne
                · rfl
          have hstripTrail : RxDBVerifyCore.CliPath.stripTrailingSlash allowTrailing
              (RxDBVerifyCore.CliPath.stripLeadingSlash s.toList) = some (joinSlash segs) := by
            rw [hafterLead]
            cases hasTrail with
            | true =>
              have ha := htrAllow rfl
              simp only [↓reduceIte, RxDBVerifyCore.CliPath.stripTrailingSlash, List.reverse_append,
                List.reverse_cons, List.reverse_nil, List.nil_append, List.cons_append, ha,
                List.reverse_reverse]
            | false =>
              simp only [Bool.false_eq_true, ↓reduceIte, List.append_nil,
                RxDBVerifyCore.CliPath.stripTrailingSlash]
              have hnl := joinSlash_last_ne_slash_ref hne hall
              cases hrev : (joinSlash segs).reverse with
              | nil => rfl
              | cons c revRest =>
                have hcne : c ≠ '/' := by
                  intro heq
                  subst heq
                  have hlastJ : (joinSlash segs).getLast? = some '/' := by
                    rw [← List.head?_reverse, hrev]; rfl
                  exact hnl hlastJ
                split
                · rename_i heq; cases heq; exact absurd rfl hcne
                · rfl
          have hmidEmpty : (joinSlash segs).isEmpty = false := List.isEmpty_eq_false_iff.mpr hneJ
          have hsp := splitSlashChars_joinSlash hne (fun seg hseg c hc => (hall seg hseg).2.2.2 c hc |>.1)
          have hallValid : segs.all RxDBVerifyCore.CliPath.isValidSeg = true :=
            List.all_eq_true.mpr fun seg hseg => (isValidSeg_iff seg).mpr (hall seg hseg)
          simp only [hhead, hlast, hfSpace, hlSpace, Bool.or_self, Bool.false_eq_true, ↓reduceIte,
            hstripTrail, hmidEmpty, hsp, hallValid]
  · exact nomatch hp

theorem isValidTlaIdent_meets :
    tlaIdentRecord.Meets RxDBVerifyCore.TlaIdent.isValidTlaIdent := by
  refine ⟨(fun _ h => nomatch h), fun p hp => ?_⟩
  rcases List.mem_cons.mp hp with rfl | hp
  · intro allowEmpty s
    unfold TlaIdentSpec HealthyTlaIdent RxDBVerifyCore.TlaIdent.isValidTlaIdent
    simp only [Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true', List.isEmpty_eq_false_iff,
      decide_eq_true_eq, List.all_eq_true, and_assoc]
    rfl
  · exact nomatch hp

private theorem pairwise_reverse_cons {α : Type} {lt : α → α → Prop} {acc : List α} {c : α}
    (hacc : acc.reverse.Pairwise lt) (hlt : ∀ a ∈ acc, lt a c) :
    (c :: acc).reverse.Pairwise lt := by
  rw [List.reverse_cons]
  exact List.pairwise_append.mpr ⟨hacc, List.pairwise_singleton lt c, fun a ha z hz => by
    have hzEq : z = c := List.mem_singleton.mp hz
    subst hzEq
    exact hlt a (List.mem_reverse.mp ha)⟩

private theorem mergeDedupGo_spec {α : Type} {lt : α → α → Prop} {ltb eqb : α → α → Bool}
    (hltb : ∀ a b, ltb a b = true ↔ lt a b)
    (heqb : ∀ a b, eqb a b = true ↔ a = b)
    (hlt_trans : ∀ a b c, lt a b → lt b c → lt a c)
    (hlt_trich : ∀ a b, lt a b ∨ a = b ∨ lt b a) :
    (fuel : Nat) → (xs ys acc : List α) →
    xs.Pairwise lt → ys.Pairwise lt → acc.reverse.Pairwise lt →
    (∀ a ∈ acc, ∀ x ∈ xs, lt a x) →
    (∀ a ∈ acc, ∀ y ∈ ys, lt a y) →
    xs.length + ys.length ≤ fuel →
    (RxDBVerifyCore.Compress.mergeDedupGo ltb eqb fuel xs ys acc).Pairwise lt ∧
    ∀ z, z ∈ RxDBVerifyCore.Compress.mergeDedupGo ltb eqb fuel xs ys acc ↔ z ∈ acc ∨ z ∈ xs ∨ z ∈ ys
  | _, [], ys, acc, _, hys, hacc, _, hacc_ys, _ => by
    unfold RxDBVerifyCore.Compress.mergeDedupGo
    rw [List.reverseAux_eq]
    refine ⟨List.pairwise_append.mpr ⟨hacc, hys, fun a ha y hy => hacc_ys a (List.mem_reverse.mp ha) y hy⟩,
      fun z => ?_⟩
    simp only [List.mem_append, List.mem_reverse, List.not_mem_nil, false_or]
  | _, x :: xs, [], acc, hxs, _, hacc, hacc_xs, _, _ => by
    unfold RxDBVerifyCore.Compress.mergeDedupGo
    rw [List.reverseAux_eq]
    refine ⟨List.pairwise_append.mpr ⟨hacc, hxs, fun a ha u hu => hacc_xs a (List.mem_reverse.mp ha) u hu⟩,
      fun z => ?_⟩
    simp only [List.mem_append, List.mem_reverse, List.not_mem_nil, or_false]
  | 0, x :: xs, y :: ys, _, _, _, _, _, _, hfuel => by
    simp only [List.length_cons] at hfuel
    omega
  | fuel + 1, x :: xs, y :: ys, acc, hxs, hys, hacc, hacc_xs, hacc_ys, hfuel => by
    have ⟨hxHead, hxTail⟩ := List.pairwise_cons.mp hxs
    have ⟨hyHead, hyTail⟩ := List.pairwise_cons.mp hys
    unfold RxDBVerifyCore.Compress.mergeDedupGo
    cases hlt : ltb x y with
    | true =>
      simp only [↓reduceIte]
      have hxy : lt x y := (hltb x y).mp hlt
      have hacc' : (x :: acc).reverse.Pairwise lt :=
        pairwise_reverse_cons hacc (fun a ha => hacc_xs a ha x List.mem_cons_self)
      have hacc_xs' : ∀ a ∈ x :: acc, ∀ u ∈ xs, lt a u := by
        intro a ha u hu
        rcases List.mem_cons.mp ha with rfl | ha'
        · exact hxHead u hu
        · exact hacc_xs a ha' u (List.mem_cons_of_mem x hu)
      have hacc_ys' : ∀ a ∈ x :: acc, ∀ v ∈ y :: ys, lt a v := by
        intro a ha v hv
        rcases List.mem_cons.mp ha with rfl | ha'
        · rcases List.mem_cons.mp hv with rfl | hv'
          · exact hxy
          · exact hlt_trans a y v hxy (hyHead v hv')
        · exact hacc_ys a ha' v hv
      have hlen' : xs.length + (y :: ys).length ≤ fuel := by
        simp only [List.length_cons] at hfuel ⊢
        omega
      have ⟨ihP, ihM⟩ := mergeDedupGo_spec hltb heqb hlt_trans hlt_trich
        fuel xs (y :: ys) (x :: acc) hxTail hys hacc' hacc_xs' hacc_ys' hlen'
      refine ⟨ihP, fun z => ?_⟩
      rw [ihM z]
      simp only [List.mem_cons]
      constructor
      · rintro ((rfl | ha) | hx | hy)
        · exact Or.inr (Or.inl (Or.inl rfl))
        · exact Or.inl ha
        · exact Or.inr (Or.inl (Or.inr hx))
        · exact Or.inr (Or.inr hy)
      · rintro (ha | (rfl | hx) | hy)
        · exact Or.inl (Or.inr ha)
        · exact Or.inl (Or.inl rfl)
        · exact Or.inr (Or.inl hx)
        · exact Or.inr (Or.inr hy)
    | false =>
      simp only [Bool.false_eq_true, ↓reduceIte]
      cases heq : eqb x y with
      | true =>
        simp only [↓reduceIte]
        have hxy : x = y := (heqb x y).mp heq
        subst hxy
        have hacc' : (x :: acc).reverse.Pairwise lt :=
          pairwise_reverse_cons hacc (fun a ha => hacc_xs a ha x List.mem_cons_self)
        have hacc_xs' : ∀ a ∈ x :: acc, ∀ u ∈ xs, lt a u := by
          intro a ha u hu
          rcases List.mem_cons.mp ha with rfl | ha'
          · exact hxHead u hu
          · exact hacc_xs a ha' u (List.mem_cons_of_mem x hu)
        have hacc_ys' : ∀ a ∈ x :: acc, ∀ v ∈ ys, lt a v := by
          intro a ha v hv
          rcases List.mem_cons.mp ha with rfl | ha'
          · exact hyHead v hv
          · exact hacc_ys a ha' v (List.mem_cons_of_mem x hv)
        have hlen' : xs.length + ys.length ≤ fuel := by
          simp only [List.length_cons] at hfuel
          omega
        have ⟨ihP, ihM⟩ := mergeDedupGo_spec hltb heqb hlt_trans hlt_trich
          fuel xs ys (x :: acc) hxTail hyTail hacc' hacc_xs' hacc_ys' hlen'
        refine ⟨ihP, fun z => ?_⟩
        rw [ihM z]
        simp only [List.mem_cons]
        constructor
        · rintro ((rfl | ha) | hx | hy)
          · exact Or.inr (Or.inl (Or.inl rfl))
          · exact Or.inl ha
          · exact Or.inr (Or.inl (Or.inr hx))
          · exact Or.inr (Or.inr (Or.inr hy))
        · rintro (ha | (rfl | hx) | (rfl | hy))
          · exact Or.inl (Or.inr ha)
          · exact Or.inl (Or.inl rfl)
          · exact Or.inr (Or.inl hx)
          · exact Or.inl (Or.inl rfl)
          · exact Or.inr (Or.inr hy)
      | false =>
        simp only [Bool.false_eq_true, ↓reduceIte]
        have hnotLt : ¬ lt x y := fun h => by
          have ht := (hltb x y).mpr h
          rw [hlt] at ht
          cases ht
        have hne : x ≠ y := fun h => by
          have ht := (heqb x y).mpr h
          rw [heq] at ht
          cases ht
        have hyx : lt y x := by
          rcases hlt_trich x y with h | h | h
          · exact absurd h hnotLt
          · exact absurd h hne
          · exact h
        have hacc' : (y :: acc).reverse.Pairwise lt :=
          pairwise_reverse_cons hacc (fun a ha => hacc_ys a ha y List.mem_cons_self)
        have hacc_xs' : ∀ a ∈ y :: acc, ∀ u ∈ x :: xs, lt a u := by
          intro a ha u hu
          rcases List.mem_cons.mp ha with rfl | ha'
          · rcases List.mem_cons.mp hu with rfl | hu'
            · exact hyx
            · exact hlt_trans a x u hyx (hxHead u hu')
          · exact hacc_xs a ha' u hu
        have hacc_ys' : ∀ a ∈ y :: acc, ∀ v ∈ ys, lt a v := by
          intro a ha v hv
          rcases List.mem_cons.mp ha with rfl | ha'
          · exact hyHead v hv
          · exact hacc_ys a ha' v (List.mem_cons_of_mem y hv)
        have hlen' : (x :: xs).length + ys.length ≤ fuel := by
          simp only [List.length_cons] at hfuel ⊢
          omega
        have ⟨ihP, ihM⟩ := mergeDedupGo_spec hltb heqb hlt_trans hlt_trich
          fuel (x :: xs) ys (y :: acc) hxs hyTail hacc' hacc_xs' hacc_ys' hlen'
        refine ⟨ihP, fun z => ?_⟩
        rw [ihM z]
        simp only [List.mem_cons]
        constructor
        · rintro ((rfl | ha) | hx | hy)
          · exact Or.inr (Or.inr (Or.inl rfl))
          · exact Or.inl ha
          · exact Or.inr (Or.inl hx)
          · exact Or.inr (Or.inr (Or.inr hy))
        · rintro (ha | hx | (rfl | hy))
          · exact Or.inl (Or.inr ha)
          · exact Or.inr (Or.inl hx)
          · exact Or.inl (Or.inl rfl)
          · exact Or.inr (Or.inr hy)

private theorem mergePairsGo_spec {α : Type} {lt : α → α → Prop} {ltb eqb : α → α → Bool}
    (hltb : ∀ a b, ltb a b = true ↔ lt a b)
    (heqb : ∀ a b, eqb a b = true ↔ a = b)
    (hlt_trans : ∀ a b c, lt a b → lt b c → lt a c)
    (hlt_trich : ∀ a b, lt a b ∨ a = b ∨ lt b a) :
    (runs acc : List (List α)) →
    (∀ r ∈ runs, r.Pairwise lt) →
    (∀ r ∈ acc, r.Pairwise lt) →
    (RxDBVerifyCore.Compress.mergePairsGo ltb eqb runs acc).length = acc.length + (runs.length + 1) / 2 ∧
    (∀ r ∈ RxDBVerifyCore.Compress.mergePairsGo ltb eqb runs acc, r.Pairwise lt) ∧
    (∀ z, (∃ r ∈ RxDBVerifyCore.Compress.mergePairsGo ltb eqb runs acc, z ∈ r) ↔
      (∃ r ∈ acc, z ∈ r) ∨ (∃ r ∈ runs, z ∈ r))
  | [], acc, _, hacc => by
    unfold RxDBVerifyCore.Compress.mergePairsGo
    refine ⟨by simp, hacc, fun z => ?_⟩
    simp
  | [r], acc, hruns, hacc => by
    unfold RxDBVerifyCore.Compress.mergePairsGo
    refine ⟨by simp, ?_, fun z => ?_⟩
    · intro r' hr'
      rcases List.mem_cons.mp hr' with rfl | hr''
      · exact hruns r' List.mem_cons_self
      · exact hacc r' hr''
    · simp only [List.mem_cons, List.not_mem_nil, or_false]
      constructor
      · rintro ⟨r', rfl | hmem, hz⟩
        · exact Or.inr ⟨r', rfl, hz⟩
        · exact Or.inl ⟨r', hmem, hz⟩
      · rintro (⟨r', hmem, hz⟩ | ⟨r', rfl, hz⟩)
        · exact ⟨r', Or.inr hmem, hz⟩
        · exact ⟨r', Or.inl rfl, hz⟩
  | r1 :: r2 :: rest, acc, hruns, hacc => by
    have hr1 : r1.Pairwise lt := hruns r1 List.mem_cons_self
    have hr2 : r2.Pairwise lt := hruns r2 (List.mem_cons_of_mem r1 List.mem_cons_self)
    have hrest : ∀ r ∈ rest, r.Pairwise lt :=
      fun r hr => hruns r (List.mem_cons_of_mem r1 (List.mem_cons_of_mem r2 hr))
    have hm := mergeDedupGo_spec hltb heqb hlt_trans hlt_trich
      (r1.length + r2.length) r1 r2 [] hr1 hr2 List.Pairwise.nil
      (fun _ h => nomatch h) (fun _ h => nomatch h) (Nat.le_refl _)
    have hacc' : ∀ r ∈ RxDBVerifyCore.Compress.mergeDedupGo ltb eqb (r1.length + r2.length) r1 r2 [] :: acc,
        r.Pairwise lt := by
      intro r hr
      rcases List.mem_cons.mp hr with rfl | hr'
      · exact hm.1
      · exact hacc r hr'
    have ⟨ihLen, ihP, ihM⟩ := mergePairsGo_spec hltb heqb hlt_trans hlt_trich
      rest (RxDBVerifyCore.Compress.mergeDedupGo ltb eqb (r1.length + r2.length) r1 r2 [] :: acc)
      hrest hacc'
    unfold RxDBVerifyCore.Compress.mergePairsGo
    refine ⟨?_, ihP, fun z => ?_⟩
    · rw [ihLen]
      simp only [List.length_cons]
      omega
    · rw [ihM z]
      constructor
      · rintro (⟨r, hr, hz⟩ | ⟨r, hr, hz⟩)
        · rcases List.mem_cons.mp hr with rfl | hr'
          · rcases (hm.2 z).mp hz with hnil | h1 | h2
            · exact nomatch hnil
            · exact Or.inr ⟨r1, List.mem_cons_self, h1⟩
            · exact Or.inr ⟨r2, List.mem_cons_of_mem r1 List.mem_cons_self, h2⟩
          · exact Or.inl ⟨r, hr', hz⟩
        · exact Or.inr ⟨r, List.mem_cons_of_mem r1 (List.mem_cons_of_mem r2 hr), hz⟩
      · rintro (⟨r, hr, hz⟩ | ⟨r, hr, hz⟩)
        · exact Or.inl ⟨r, List.mem_cons_of_mem _ hr, hz⟩
        · rcases List.mem_cons.mp hr with rfl | hr1'
          · exact Or.inl ⟨_, List.mem_cons_self, (hm.2 z).mpr (Or.inr (Or.inl hz))⟩
          · rcases List.mem_cons.mp hr1' with rfl | hr2'
            · exact Or.inl ⟨_, List.mem_cons_self, (hm.2 z).mpr (Or.inr (Or.inr hz))⟩
            · exact Or.inr ⟨r, hr2', hz⟩

private theorem mergeAllGo_spec {α : Type} {lt : α → α → Prop} {ltb eqb : α → α → Bool}
    (hltb : ∀ a b, ltb a b = true ↔ lt a b)
    (heqb : ∀ a b, eqb a b = true ↔ a = b)
    (hlt_trans : ∀ a b c, lt a b → lt b c → lt a c)
    (hlt_trich : ∀ a b, lt a b ∨ a = b ∨ lt b a) :
    (fuel : Nat) → (runs : List (List α)) →
    (∀ r ∈ runs, r.Pairwise lt) →
    runs.length ≤ fuel + 1 →
    (RxDBVerifyCore.Compress.mergeAllGo ltb eqb fuel runs).Pairwise lt ∧
    ∀ z, z ∈ RxDBVerifyCore.Compress.mergeAllGo ltb eqb fuel runs ↔ ∃ r ∈ runs, z ∈ r
  | _, [], _, _ => by
    unfold RxDBVerifyCore.Compress.mergeAllGo
    exact ⟨List.Pairwise.nil, fun _ => by simp⟩
  | _, [r], hruns, _ => by
    unfold RxDBVerifyCore.Compress.mergeAllGo
    exact ⟨hruns r List.mem_cons_self, fun _ => by simp⟩
  | 0, r1 :: r2 :: rest, _, hlen => by
    simp only [List.length_cons] at hlen
    omega
  | fuel + 1, r1 :: r2 :: rest, hruns, hlen => by
    have ⟨hpLen, hpP, hpM⟩ := mergePairsGo_spec hltb heqb hlt_trans hlt_trich
      (r1 :: r2 :: rest) [] hruns (fun _ h => nomatch h)
    have hnextLen : (RxDBVerifyCore.Compress.mergePairsGo ltb eqb (r1 :: r2 :: rest) []).length ≤ fuel + 1 := by
      rw [hpLen]
      simp only [List.length_nil, List.length_cons] at hlen ⊢
      omega
    have ⟨ihP, ihM⟩ := mergeAllGo_spec hltb heqb hlt_trans hlt_trich
      fuel (RxDBVerifyCore.Compress.mergePairsGo ltb eqb (r1 :: r2 :: rest) []) hpP hnextLen
    unfold RxDBVerifyCore.Compress.mergeAllGo
    refine ⟨ihP, fun z => ?_⟩
    rw [ihM z, hpM z]
    simp only [List.not_mem_nil, false_and, exists_false, false_or]

private theorem toSingletonsGo_spec {α : Type} {lt : α → α → Prop} :
    (xs : List α) → (acc : List (List α)) →
    (∀ r ∈ acc, r.Pairwise lt) →
    (∀ r ∈ RxDBVerifyCore.Compress.toSingletonsGo xs acc, r.Pairwise lt) ∧
    (∀ z, (∃ r ∈ RxDBVerifyCore.Compress.toSingletonsGo xs acc, z ∈ r) ↔
      (∃ r ∈ acc, z ∈ r) ∨ z ∈ xs)
  | [], acc, hacc => by
    unfold RxDBVerifyCore.Compress.toSingletonsGo
    exact ⟨hacc, fun _ => by simp⟩
  | x :: xs, acc, hacc => by
    have hacc' : ∀ r ∈ [x] :: acc, r.Pairwise lt := by
      intro r hr
      rcases List.mem_cons.mp hr with rfl | hr'
      · exact List.pairwise_singleton lt x
      · exact hacc r hr'
    have ⟨ihP, ihM⟩ := toSingletonsGo_spec (lt := lt) xs ([x] :: acc) hacc'
    unfold RxDBVerifyCore.Compress.toSingletonsGo
    refine ⟨ihP, fun z => ?_⟩
    rw [ihM z]
    simp only [List.mem_cons]
    constructor
    · rintro (⟨r, rfl | hmem, hz⟩ | hxs)
      · exact Or.inr (Or.inl (List.mem_singleton.mp hz))
      · exact Or.inl ⟨r, hmem, hz⟩
      · exact Or.inr (Or.inr hxs)
    · rintro (⟨r, hmem, hz⟩ | rfl | hxs)
      · exact Or.inl ⟨r, Or.inr hmem, hz⟩
      · exact Or.inl ⟨[z], Or.inl rfl, List.mem_singleton.mpr rfl⟩
      · exact Or.inr hxs

private theorem sortDedup_spec {α : Type} {lt : α → α → Prop} {ltb eqb : α → α → Bool}
    (hltb : ∀ a b, ltb a b = true ↔ lt a b)
    (heqb : ∀ a b, eqb a b = true ↔ a = b)
    (hlt_trans : ∀ a b c, lt a b → lt b c → lt a c)
    (hlt_trich : ∀ a b, lt a b ∨ a = b ∨ lt b a)
    (xs : List α) :
    (RxDBVerifyCore.Compress.sortDedup ltb eqb xs).Pairwise lt ∧
    ∀ a, a ∈ xs ↔ a ∈ RxDBVerifyCore.Compress.sortDedup ltb eqb xs := by
  have ⟨hsP, hsM⟩ := toSingletonsGo_spec (lt := lt) xs [] (fun _ h => nomatch h)
  have ⟨hmP, hmM⟩ := mergeAllGo_spec hltb heqb hlt_trans hlt_trich
    (RxDBVerifyCore.Compress.toSingletonsGo xs []).length
    (RxDBVerifyCore.Compress.toSingletonsGo xs [])
    hsP (Nat.le_succ _)
  unfold RxDBVerifyCore.Compress.sortDedup
  refine ⟨hmP, fun a => ?_⟩
  rw [hmM a, hsM a]
  simp only [List.not_mem_nil, false_and, exists_false, false_or]

private theorem zipIndexGo_eq {α : Type} (ys : List α) (n : Nat) (acc : List (α × Nat)) :
    RxDBVerifyCore.Compress.zipIndexGo n ys acc = acc.reverse ++ ys.zip (List.range' n ys.length) := by
  induction ys generalizing n acc with
  | nil => simp [RxDBVerifyCore.Compress.zipIndexGo]
  | cons y ys' ih =>
    simp [RxDBVerifyCore.Compress.zipIndexGo, List.range'_succ, ih]

private theorem sortDedupStr_spec (xs : List String) :
    (RxDBVerifyCore.Compress.sortDedupStr xs).Pairwise (· < ·) ∧
    ∀ a, a ∈ xs ↔ a ∈ RxDBVerifyCore.Compress.sortDedupStr xs :=
  sortDedup_spec (lt := (· < ·))
    (fun a b => decide_eq_true_iff (p := a < b))
    (fun _ _ => beq_iff_eq)
    (fun _ _ _ => Std.lt_trans) Std.lt_trichotomy xs

private theorem map_fst_zip_range'_ref {α : Type} (ys : List α) (start : Nat) :
    (ys.zip (List.range' start ys.length)).map Prod.fst = ys := by
  induction ys generalizing start with
  | nil => rfl
  | cons y ys' ih => simp [List.range'_succ, ih]

private theorem map_snd_zip_range'_ref {α : Type} (ys : List α) (start : Nat) :
    (ys.zip (List.range' start ys.length)).map Prod.snd = List.range' start ys.length := by
  induction ys generalizing start with
  | nil => rfl
  | cons y ys' ih => simp [List.range'_succ, ih]

private theorem length_zip_range'_ref {α : Type} (ys : List α) (start : Nat) :
    (ys.zip (List.range' start ys.length)).length = ys.length := by
  induction ys generalizing start with
  | nil => rfl
  | cons y ys' ih => simp [List.range'_succ, ih]

theorem compressOrdinals_meets :
    ordinalCompressRecord.Meets RxDBVerifyCore.Compress.compressOrdinals := by
  refine ⟨(fun _ h => nomatch h), fun p hp => ?_⟩
  simp only [ordinalCompressRecord, List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl
  · intro xs
    unfold KeysSortedStr RxDBVerifyCore.Compress.compressOrdinals
    rw [zipIndexGo_eq, List.reverse_nil, List.nil_append, map_fst_zip_range'_ref]
    exact (sortDedupStr_spec xs).1
  · intro xs x
    unfold RxDBVerifyCore.Compress.compressOrdinals
    rw [zipIndexGo_eq, List.reverse_nil, List.nil_append, map_fst_zip_range'_ref]
    exact (sortDedupStr_spec xs).2 x
  · intro xs
    unfold ContiguousIdsStr RxDBVerifyCore.Compress.compressOrdinals
    rw [zipIndexGo_eq, List.reverse_nil, List.nil_append, map_snd_zip_range'_ref, length_zip_range'_ref]

private theorem sortDedupNat_spec (xs : List Nat) :
    (RxDBVerifyCore.Compress.sortDedupNat xs).Pairwise (· < ·) ∧
    ∀ a, a ∈ xs ↔ a ∈ RxDBVerifyCore.Compress.sortDedupNat xs :=
  sortDedup_spec (lt := (· < ·))
    (fun a b => decide_eq_true_iff (p := a < b))
    (fun _ _ => beq_iff_eq)
    (fun _ _ _ => Nat.lt_trans) Nat.lt_trichotomy xs

theorem compressTicks_meets :
    tickCompressRecord.Meets RxDBVerifyCore.Compress.compressTicks := by
  refine ⟨(fun _ h => nomatch h), fun p hp => ?_⟩
  simp only [tickCompressRecord, List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl
  · intro xs
    unfold KeysSortedNat RxDBVerifyCore.Compress.compressTicks
    rw [zipIndexGo_eq, List.reverse_nil, List.nil_append, map_fst_zip_range'_ref]
    exact (sortDedupNat_spec xs).1
  · intro xs x
    unfold RxDBVerifyCore.Compress.compressTicks
    rw [zipIndexGo_eq, List.reverse_nil, List.nil_append, map_fst_zip_range'_ref]
    exact (sortDedupNat_spec xs).2 x
  · intro xs
    unfold ContiguousIdsNat RxDBVerifyCore.Compress.compressTicks
    rw [zipIndexGo_eq, List.reverse_nil, List.nil_append, map_snd_zip_range'_ref, length_zip_range'_ref]

private theorem core_exactMatch_eq (v t : Nat) (d : Bool) :
    RxDBVerifyCore.AssumedVersion.exactMatch v t d = exactHistoryMatch v t d := rfl

private theorem core_msMatch_eq (v t : Nat) (d : Bool) :
    RxDBVerifyCore.AssumedVersion.msMatch v t d = msHistoryMatch v t d := rfl

theorem resolveAssumedVersion_meets :
    assumedVersionRecord.Meets RxDBVerifyCore.AssumedVersion.resolveAssumedVersion := by
  refine ⟨(fun _ h => nomatch h), fun p hp => ?_⟩
  rcases List.mem_cons.mp hp with rfl | hp
  · intro h v t d m
    unfold AssumedVersionSpec RxDBVerifyCore.AssumedVersion.resolveAssumedVersion
    rw [core_exactMatch_eq, core_msMatch_eq]
    cases h.reverse.find? (exactHistoryMatch v t d) with
    | some e => rfl
    | none =>
      by_cases hmod : t % 10000 = 0
      · simp only [hmod, beq_self_eq_true, ↓reduceIte]
        cases h.reverse.find? (msHistoryMatch v t d) with
        | some e => rfl
        | none => rfl
      · have hf : (t % 10000 == 0) = false := beq_false_of_ne hmod
        simp only [hmod, hf, Bool.false_eq_true, ↓reduceIte]
  · exact nomatch hp

private theorem core_listContainsSub_eq : (needle hay : List Char) →
    RxDBVerifyCore.TlcOutcome.listContainsSub needle hay = Healthy.listContainsSub needle hay
  | [], [] => rfl
  | [], _ :: _ => rfl
  | _ :: _, [] => rfl
  | n :: ns, c :: cs => by
    unfold RxDBVerifyCore.TlcOutcome.listContainsSub Healthy.listContainsSub
    rw [core_listContainsSub_eq (n :: ns) cs]

private theorem core_expectedInvariants_eq :
    RxDBVerifyCore.TlcOutcome.expectedInvariants = Healthy.expectedInvariants := rfl

theorem checkTlcOutcome_meets :
    tlcOutcomeRecord.Meets RxDBVerifyCore.TlcOutcome.checkTlcOutcome := by
  refine ⟨(fun _ h => nomatch h), fun p hp => ?_⟩
  rcases List.mem_cons.mp hp with rfl | hp
  · intro exp rc out
    unfold TlcOutcomeSpec HealthyTlcOutcome RxDBVerifyCore.TlcOutcome.checkTlcOutcome
      RxDBVerifyCore.TlcOutcome.containsSubstr HasSubstr
    cases exp with
    | none =>
      simp only [Bool.and_eq_true, beq_iff_eq, core_listContainsSub_eq]
    | some tag =>
      by_cases hd : tag = "Deadlock"
      · subst hd
        simp only [Bool.and_eq_true, beq_iff_eq, core_listContainsSub_eq]
      · by_cases ht : tag = "TraceReachedEnd"
        · subst ht
          simp only [Bool.and_eq_true, beq_iff_eq, core_listContainsSub_eq]
        · split
          · cases ‹some tag = none›
          · rename_i heq; exact absurd (Option.some.inj heq) hd
          · rename_i heq; exact absurd (Option.some.inj heq) ht
          · rename_i inv _ _ heq
            have hinv : tag = inv := Option.some.inj heq
            subst hinv
            simp only [Bool.and_eq_true, List.contains_eq_mem, decide_eq_true_eq,
              beq_iff_eq, core_expectedInvariants_eq, core_listContainsSub_eq, and_assoc]
  · exact nomatch hp

@[expose] def iso8601Impl : Implementation iso8601Deliverable where
  subject := RxDBVerifyCore.Iso8601.parseIso8601UtcTicks
  meets := parseIso8601UtcTicks_meets

@[expose] def cliPathImpl : Implementation cliPathDeliverable where
  subject := RxDBVerifyCore.CliPath.isValidCliPath
  meets := isValidCliPath_meets

@[expose] def tlaIdentImpl : Implementation tlaIdentDeliverable where
  subject := RxDBVerifyCore.TlaIdent.isValidTlaIdent
  meets := isValidTlaIdent_meets

@[expose] def ordinalCompressImpl : Implementation ordinalCompressDeliverable where
  subject := RxDBVerifyCore.Compress.compressOrdinals
  meets := compressOrdinals_meets

@[expose] def tickCompressImpl : Implementation tickCompressDeliverable where
  subject := RxDBVerifyCore.Compress.compressTicks
  meets := compressTicks_meets

@[expose] def assumedVersionImpl : Implementation assumedVersionDeliverable where
  subject := RxDBVerifyCore.AssumedVersion.resolveAssumedVersion
  meets := resolveAssumedVersion_meets

@[expose] def tlcOutcomeImpl : Implementation tlcOutcomeDeliverable where
  subject := RxDBVerifyCore.TlcOutcome.checkTlcOutcome
  meets := checkTlcOutcome_meets

@[expose] def iso8601Runs : Runs iso8601Deliverable where
  executable := `«rxdb-verify»

@[expose] def cliPathRuns : Runs cliPathDeliverable where
  executable := `«rxdb-verify»

@[expose] def tlaIdentRuns : Runs tlaIdentDeliverable where
  executable := `«rxdb-verify»

@[expose] def ordinalCompressRuns : Runs ordinalCompressDeliverable where
  executable := `«rxdb-verify»

@[expose] def tickCompressRuns : Runs tickCompressDeliverable where
  executable := `«rxdb-verify»

@[expose] def assumedVersionRuns : Runs assumedVersionDeliverable where
  executable := `«rxdb-verify»

@[expose] def tlcOutcomeRuns : Runs tlcOutcomeDeliverable where
  executable := `«rxdb-verify»

end RxDBVerifySpecification.Refinement
