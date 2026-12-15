module

public import RxDBVerifySpecification.Healthy

public section

namespace RxDBVerifySpecification.Spec

open RxDBVerifySpecification.Healthy

@[expose] def Iso8601Spec (s : String) (res : Option Nat) : Prop :=
  ∀ t : Nat, res = some t ↔ ∃ inst : CalendarInstant, inst.format = s ∧ inst.utcTicks = t

@[expose] def CliPathSpec (allowTrailing : Bool) (s : String) (ok : Bool) : Prop :=
  ok = true ↔ HealthyCliPath allowTrailing s

@[expose] def TlaIdentSpec (allowEmpty : Bool) (s : String) (ok : Bool) : Prop :=
  ok = true ↔ HealthyTlaIdent allowEmpty s

@[expose] def KeysSortedStr (ps : List (String × Nat)) : Prop :=
  (ps.map Prod.fst).Pairwise (· < ·)

@[expose] def ExactKeysStr (xs : List String) (ps : List (String × Nat)) : Prop :=
  ∀ x : String, x ∈ xs ↔ x ∈ ps.map Prod.fst

@[expose] def ContiguousIdsStr (ps : List (String × Nat)) : Prop :=
  ps.map Prod.snd = List.range' 1 ps.length

@[expose] def OrdinalCompressSpec (xs : List String) (ps : List (String × Nat)) : Prop :=
  KeysSortedStr ps ∧ ExactKeysStr xs ps ∧ ContiguousIdsStr ps

@[expose] def KeysSortedNat (ps : List (Nat × Nat)) : Prop :=
  (ps.map Prod.fst).Pairwise (· < ·)

@[expose] def ExactKeysNat (xs : List Nat) (ps : List (Nat × Nat)) : Prop :=
  ∀ x : Nat, x ∈ xs ↔ x ∈ ps.map Prod.fst

@[expose] def ContiguousIdsNat (ps : List (Nat × Nat)) : Prop :=
  ps.map Prod.snd = List.range' 1 ps.length

@[expose] def TickCompressSpec (xs : List Nat) (ps : List (Nat × Nat)) : Prop :=
  KeysSortedNat ps ∧ ExactKeysNat xs ps ∧ ContiguousIdsNat ps

@[expose] def exactHistoryMatch (aVal aRawTicks : Nat) (aIsDel : Bool)
    (e : Nat × Nat × Bool × Nat) : Bool :=
  e.1 == aVal && e.2.1 == aRawTicks && e.2.2.1 == aIsDel

@[expose] def msHistoryMatch (aVal aRawTicks : Nat) (aIsDel : Bool)
    (e : Nat × Nat × Bool × Nat) : Bool :=
  e.1 == aVal && (e.2.1 / 10000) == (aRawTicks / 10000) && e.2.2.1 == aIsDel

@[expose] def AssumedVersionSpec (history : List (Nat × Nat × Bool × Nat))
    (aVal aRawTicks : Nat) (aIsDel : Bool) (mismatchVer out : Nat) : Prop :=
  match history.reverse.find? (exactHistoryMatch aVal aRawTicks aIsDel) with
  | some e => out = e.2.2.2
  | none =>
    if aRawTicks % 10000 = 0 then
      match history.reverse.find? (msHistoryMatch aVal aRawTicks aIsDel) with
      | some e => out = e.2.2.2
      | none => out = mismatchVer
    else
      out = mismatchVer

@[expose] def TlcOutcomeSpec (expectFailure : Option String) (exitCode : Int)
    (stdout : String) (ok : Bool) : Prop :=
  ok = true ↔ HealthyTlcOutcome expectFailure exitCode stdout

theorem digitChar_toNat : {d : Nat} → d < 10 → (digitChar d).toNat = 48 + d
  | 0, _ => rfl
  | 1, _ => rfl
  | 2, _ => rfl
  | 3, _ => rfl
  | 4, _ => rfl
  | 5, _ => rfl
  | 6, _ => rfl
  | 7, _ => rfl
  | 8, _ => rfl
  | 9, _ => rfl
  | _ + 10, h => absurd h (by omega)

theorem digitChar_inj {a b : Nat} (ha : a < 10) (hb : b < 10)
    (h : digitChar a = digitChar b) : a = b := by
  have hval := congrArg Char.toNat h
  rw [digitChar_toNat ha, digitChar_toNat hb] at hval
  omega

theorem formatFixedDigits_length (w v : Nat) : (formatFixedDigits w v).length = w := by
  induction w generalizing v with
  | zero => rfl
  | succ w ih =>
    simp [formatFixedDigits, ih]

theorem formatFixedDigits_inj : (w : Nat) → {a b : Nat} →
    a < 10 ^ w → b < 10 ^ w →
    formatFixedDigits w a = formatFixedDigits w b → a = b
  | 0, a, b, ha, hb, _ => by
    simp only [Nat.pow_zero] at ha hb
    omega
  | w + 1, a, b, ha, hb, heq => by
    simp only [formatFixedDigits] at heq
    have hlen : (formatFixedDigits w (a / 10)).length = (formatFixedDigits w (b / 10)).length := by
      rw [formatFixedDigits_length, formatFixedDigits_length]
    have ⟨hpref, hlast⟩ := List.append_inj heq hlen
    have hmod : a % 10 = b % 10 :=
      digitChar_inj (Nat.mod_lt a (by decide)) (Nat.mod_lt b (by decide)) (List.cons.inj hlast).1
    have hdivA : a / 10 < 10 ^ w := by
      rw [Nat.pow_succ, Nat.mul_comm] at ha
      exact Nat.div_lt_of_lt_mul ha
    have hdivB : b / 10 < 10 ^ w := by
      rw [Nat.pow_succ, Nat.mul_comm] at hb
      exact Nat.div_lt_of_lt_mul hb
    have hdiv : a / 10 = b / 10 := formatFixedDigits_inj w hdivA hdivB hpref
    omega

theorem list_map_digitChar_inj : {xs ys : List Nat} →
    (∀ d ∈ xs, d < 10) → (∀ d ∈ ys, d < 10) →
    xs.map digitChar = ys.map digitChar → xs = ys
  | [], [], _, _, _ => rfl
  | x :: xs, y :: ys, hx, hy, h => by
    simp only [List.map_cons, List.cons.injEq] at h
    have hxy := digitChar_inj (hx x List.mem_cons_self) (hy y List.mem_cons_self) h.1
    have hxs := list_map_digitChar_inj
      (fun d hd => hx d (List.mem_cons_of_mem x hd))
      (fun d hd => hy d (List.mem_cons_of_mem y hd))
      h.2
    rw [hxy, hxs]

theorem digitChar_ne_non_digit (d : Nat) (hd : d < 10) (c : Char)
    (hc : c = 'Z' ∨ c = 'z' ∨ c = '+' ∨ c = '-' ∨ c = '.') : digitChar d ≠ c := by
  intro heq
  have hval := congrArg Char.toNat heq
  rw [digitChar_toNat hd] at hval
  rcases hc with rfl | rfl | rfl | rfl | rfl
  · change 48 + d = 90 at hval; omega
  · change 48 + d = 122 at hval; omega
  · change 48 + d = 43 at hval; omega
  · change 48 + d = 45 at hval; omega
  · change 48 + d = 46 at hval; omega

theorem offsetFormat_head (o : IsoOffset) :
    ∃ c, o.formatChars.head? = some c ∧ (c = 'Z' ∨ c = 'z' ∨ c = '+' ∨ c = '-') := by
  cases o with
  | utc u =>
    cases u
    · exact ⟨'z', rfl, Or.inr (Or.inl rfl)⟩
    · exact ⟨'Z', rfl, Or.inl rfl⟩
  | signed p h m =>
    cases p
    · exact ⟨'-', rfl, Or.inr (Or.inr (Or.inr rfl))⟩
    · exact ⟨'+', rfl, Or.inr (Or.inr (Or.inl rfl))⟩

theorem frac_and_offset_inj {ds₁ ds₂ : List Nat} {o₁ o₂ : IsoOffset}
    (hd₁ : ∀ d ∈ ds₁, d < 10) (hd₂ : ∀ d ∈ ds₂, d < 10)
    (heq : ds₁.map digitChar ++ o₁.formatChars = ds₂.map digitChar ++ o₂.formatChars) :
    ds₁ = ds₂ ∧ o₁.formatChars = o₂.formatChars := by
  induction ds₁ generalizing ds₂ with
  | nil =>
    cases ds₂ with
    | nil => exact ⟨rfl, heq⟩
    | cons d ds₂' =>
      simp only [List.map_nil, List.nil_append, List.map_cons, List.cons_append] at heq
      obtain ⟨c, hc, hkind⟩ := offsetFormat_head o₁
      rw [heq] at hc
      simp only [List.head?_cons, Option.some.injEq] at hc
      exact absurd hc (digitChar_ne_non_digit d (hd₂ d List.mem_cons_self) c (by
        rcases hkind with h | h | h | h
        · exact Or.inl h
        · exact Or.inr (Or.inl h)
        · exact Or.inr (Or.inr (Or.inl h))
        · exact Or.inr (Or.inr (Or.inr (Or.inl h)))))
  | cons d₁ ds₁' ih =>
    cases ds₂ with
    | nil =>
      simp only [List.map_nil, List.nil_append, List.map_cons, List.cons_append] at heq
      obtain ⟨c, hc, hkind⟩ := offsetFormat_head o₂
      rw [← heq] at hc
      simp only [List.head?_cons, Option.some.injEq] at hc
      exact absurd hc (digitChar_ne_non_digit d₁ (hd₁ d₁ List.mem_cons_self) c (by
        rcases hkind with h | h | h | h
        · exact Or.inl h
        · exact Or.inr (Or.inl h)
        · exact Or.inr (Or.inr (Or.inl h))
        · exact Or.inr (Or.inr (Or.inr (Or.inl h)))))
    | cons d₂ ds₂' =>
      simp only [List.map_cons, List.cons_append, List.cons.injEq] at heq
      have hdEq := digitChar_inj (hd₁ d₁ List.mem_cons_self) (hd₂ d₂ List.mem_cons_self) heq.1
      have ⟨hds, ho⟩ := ih
        (fun d hd => hd₁ d (List.mem_cons_of_mem d₁ hd))
        (fun d hd => hd₂ d (List.mem_cons_of_mem d₂ hd))
        heq.2
      exact ⟨by rw [hdEq, hds], ho⟩

theorem offset_inj {o₁ o₂ : IsoOffset} (hv₁ : o₁.valid) (hv₂ : o₂.valid)
    (h : o₁.formatChars = o₂.formatChars) : o₁ = o₂ := by
  cases o₁ with
  | utc u₁ =>
    cases o₂ with
    | utc u₂ =>
      cases u₁ <;> cases u₂ <;> simp [IsoOffset.formatChars] at h ⊢
    | signed p₂ h₂ m₂ =>
      cases u₁ <;> cases p₂ <;> simp [IsoOffset.formatChars] at h
  | signed p₁ h₁ m₁ =>
    cases o₂ with
    | utc u₂ =>
      cases p₁ <;> cases u₂ <;> simp [IsoOffset.formatChars] at h
    | signed p₂ h₂ m₂ =>
      simp only [IsoOffset.formatChars, List.cons.injEq] at h
      have hp : p₁ = p₂ := by
        cases p₁ <;> cases p₂ <;> simp at h ⊢
      have hlen : (formatFixedDigits 2 h₁).length = (formatFixedDigits 2 h₂).length := by
        rw [formatFixedDigits_length, formatFixedDigits_length]
      have ⟨hh, hrest⟩ := List.append_inj h.2 hlen
      have hm := (List.cons.inj hrest).2
      have hh1 : h₁ < 10 ^ 2 := by
        rcases hv₁.2 with hlt | ⟨heq, _⟩ <;> omega
      have hh2 : h₂ < 10 ^ 2 := by
        rcases hv₂.2 with hlt | ⟨heq, _⟩ <;> omega
      have hm1 : m₁ < 10 ^ 2 := by have := hv₁.1; omega
      have hm2 : m₂ < 10 ^ 2 := by have := hv₂.1; omega
      have hhEq := formatFixedDigits_inj 2 hh1 hh2 hh
      have hmEq := formatFixedDigits_inj 2 hm1 hm2 hm
      rw [hp, hhEq, hmEq]

theorem daysInMonth_le_31 (y m : Nat) : daysInMonth y m ≤ 31 := by
  unfold daysInMonth
  cases m with
  | zero => exact Nat.zero_le _
  | succ m =>
    cases m with
    | zero => exact Nat.le_refl _
    | succ m =>
      cases m with
      | zero => cases isLeapYear y <;> simp
      | succ m =>
        cases m with
        | zero => exact Nat.le_refl _
        | succ m =>
          cases m with
          | zero => exact Nat.le_succ _
          | succ m =>
            cases m with
            | zero => exact Nat.le_refl _
            | succ m =>
              cases m with
              | zero => exact Nat.le_succ _
              | succ m =>
                cases m with
                | zero => exact Nat.le_refl _
                | succ m =>
                  cases m with
                  | zero => exact Nat.le_refl _
                  | succ m =>
                    cases m with
                    | zero => exact Nat.le_succ _
                    | succ m =>
                      cases m with
                      | zero => exact Nat.le_refl _
                      | succ m =>
                        cases m with
                        | zero => exact Nat.le_succ _
                        | succ m =>
                          cases m with
                          | zero => exact Nat.le_refl _
                          | succ _ => exact Nat.zero_le _

theorem calendarInstant_format_inj {a b : CalendarInstant}
    (h : a.format = b.format) : a = b := by
  have hchars : a.formatChars = b.formatChars := by
    have hlist := congrArg String.toList h
    simpa [CalendarInstant.format, String.toList_ofList] using hlist
  simp only [CalendarInstant.formatChars, List.append_assoc, List.cons_append, List.nil_append] at hchars
  have split1 := List.append_inj hchars (by rw [formatFixedDigits_length, formatFixedDigits_length])
  have hYear : a.year = b.year :=
    formatFixedDigits_inj 4 (by have := a.yearValid.2; omega) (by have := b.yearValid.2; omega) split1.1
  have rest1 := (List.cons.inj split1.2).2
  have split2 := List.append_inj rest1 (by rw [formatFixedDigits_length, formatFixedDigits_length])
  have hMonth : a.month = b.month :=
    formatFixedDigits_inj 2 (by have := a.monthValid.2; omega) (by have := b.monthValid.2; omega) split2.1
  have rest2 := (List.cons.inj split2.2).2
  have split3 := List.append_inj rest2 (by rw [formatFixedDigits_length, formatFixedDigits_length])
  have hDay : a.day = b.day := by
    have hda : a.day < 10 ^ 2 := by
      have := a.dayValid.2
      have := daysInMonth_le_31 a.year a.month
      omega
    have hdb : b.day < 10 ^ 2 := by
      have := b.dayValid.2
      have := daysInMonth_le_31 b.year b.month
      omega
    exact formatFixedDigits_inj 2 hda hdb split3.1
  have hTchar := (List.cons.inj split3.2).1
  have hUpperT : a.upperT = b.upperT := by
    cases haT : a.upperT <;> cases hbT : b.upperT <;> simp [haT, hbT] at hTchar ⊢
  have rest3 := (List.cons.inj split3.2).2
  have split4 := List.append_inj rest3 (by rw [formatFixedDigits_length, formatFixedDigits_length])
  have hHour : a.hour = b.hour :=
    formatFixedDigits_inj 2 (by have := a.hourValid; omega) (by have := b.hourValid; omega) split4.1
  have rest4 := (List.cons.inj split4.2).2
  have split5 := List.append_inj rest4 (by rw [formatFixedDigits_length, formatFixedDigits_length])
  have hMin : a.minute = b.minute :=
    formatFixedDigits_inj 2 (by have := a.minuteValid; omega) (by have := b.minuteValid; omega) split5.1
  have rest5 := (List.cons.inj split5.2).2
  have split6 := List.append_inj rest5 (by rw [formatFixedDigits_length, formatFixedDigits_length])
  have hSec : a.second = b.second :=
    formatFixedDigits_inj 2 (by have := a.secondValid; omega) (by have := b.secondValid; omega) split6.1
  have rest6 := split6.2
  have hFracOff : a.fracDigits = b.fracDigits ∧ a.offset = b.offset := by
    cases haF : a.fracDigits with
    | nil =>
      cases hbF : b.fracDigits with
      | nil =>
        simp only [haF, hbF, List.nil_append] at rest6
        exact ⟨rfl, offset_inj a.offsetValid b.offsetValid rest6⟩
      | cons d ds =>
        simp only [haF, hbF, List.nil_append, List.cons_append] at rest6
        obtain ⟨c, hc, hkind⟩ := offsetFormat_head a.offset
        rw [rest6] at hc
        simp only [List.head?_cons, Option.some.injEq] at hc
        rcases hkind with h1 | h1 | h1 | h1 <;> rw [← hc] at h1 <;> cases h1
    | cons d₁ ds₁ =>
      cases hbF : b.fracDigits with
      | nil =>
        simp only [haF, hbF, List.nil_append, List.cons_append] at rest6
        obtain ⟨c, hc, hkind⟩ := offsetFormat_head b.offset
        rw [← rest6] at hc
        simp only [List.head?_cons, Option.some.injEq] at hc
        rcases hkind with h1 | h1 | h1 | h1 <;> rw [← hc] at h1 <;> cases h1
      | cons d₂ ds₂ =>
        simp only [haF, hbF, List.cons_append, List.cons.injEq] at rest6
        have htail : (d₁ :: ds₁).map digitChar ++ a.offset.formatChars =
            (d₂ :: ds₂).map digitChar ++ b.offset.formatChars := by
          simpa [List.map_cons, List.cons_append] using rest6.2
        have ⟨hds, hoff⟩ := frac_and_offset_inj
          (by simpa [haF] using a.fracDigitsValid)
          (by simpa [hbF] using b.fracDigitsValid)
          htail
        exact ⟨hds, offset_inj a.offsetValid b.offsetValid hoff⟩
  cases a
  cases b
  simp only at hYear hMonth hDay hUpperT hHour hMin hSec hFracOff
  rcases hFracOff with ⟨hF, hO⟩
  subst hYear hMonth hDay hUpperT hHour hMin hSec hF hO
  rfl

theorem iso8601Spec_unique {s : String} {r₁ r₂ : Option Nat}
    (h₁ : Iso8601Spec s r₁) (h₂ : Iso8601Spec s r₂) : r₁ = r₂ := by
  cases r₁ with
  | none =>
    cases r₂ with
    | none => rfl
    | some t =>
      have ⟨inst, hf, ht⟩ := (h₂ t).mp rfl
      have hne := (h₁ t).mpr ⟨inst, hf, ht⟩
      cases hne
  | some t₁ =>
    cases r₂ with
    | none =>
      have ⟨inst, hf, ht⟩ := (h₁ t₁).mp rfl
      have hne := (h₂ t₁).mpr ⟨inst, hf, ht⟩
      cases hne
    | some t₂ =>
      have ⟨i₁, hf₁, ht₁⟩ := (h₁ t₁).mp rfl
      have ⟨i₂, hf₂, ht₂⟩ := (h₂ t₂).mp rfl
      have hi : i₁ = i₂ := calendarInstant_format_inj (hf₁.trans hf₂.symm)
      subst hi
      exact congrArg some (ht₁.symm.trans ht₂)

theorem iso8601Spec_exists (s : String) : ∃ r : Option Nat, Iso8601Spec s r := by
  by_cases h : HealthyIso8601 s
  · obtain ⟨inst, hfmt⟩ := h
    refine ⟨some inst.utcTicks, fun t => ?_⟩
    constructor
    · intro hEq
      exact ⟨inst, hfmt, Option.some.inj hEq⟩
    · rintro ⟨inst', hfmt', hticks⟩
      have hi : inst' = inst := calendarInstant_format_inj (hfmt'.trans hfmt.symm)
      subst hi
      exact congrArg some hticks
  · refine ⟨none, fun t => ?_⟩
    constructor
    · intro hEq
      exact nomatch hEq
    · rintro ⟨inst, hfmt, _⟩
      exact absurd ⟨inst, hfmt⟩ h

theorem tlaIdent_no_injection {allowEmpty : Bool} {s : String}
    (h : HealthyTlaIdent allowEmpty s) :
    ∀ c ∈ s.toList, c ≠ '"' ∧ c ≠ '\\' ∧ c ≠ '\n' ∧ c ≠ '\r' ∧ isAsciiControl c = false := by
  intro c hc
  have hsafe := h.2.2 c hc
  have hq : c ≠ '"' := by intro heq; subst heq; simp [isSafeTlaChar] at hsafe
  have hbs : c ≠ '\\' := by intro heq; subst heq; simp [isSafeTlaChar] at hsafe
  have hnl : c ≠ '\n' := by intro heq; subst heq; simp [isSafeTlaChar] at hsafe
  have hcr : c ≠ '\r' := by intro heq; subst heq; simp [isSafeTlaChar] at hsafe
  have hctrl : isAsciiControl c = false := by
    simp only [isSafeTlaChar, Bool.or_eq_true, Bool.and_eq_true, decide_eq_true_eq,
      beq_iff_eq] at hsafe
    simp only [isAsciiControl, Bool.or_eq_false_iff, decide_eq_false_iff_not, beq_eq_false_iff_ne]
    rcases hsafe with (((((((h1 | h2) | h3) | h4) | h5) | h6) | h7) | h8) | h9
    · have ha : 65 ≤ c.toNat := h1.1
      have hz : c.toNat ≤ 90 := h1.2
      exact ⟨by omega, by omega⟩
    · have ha : 97 ≤ c.toNat := h2.1
      have hz : c.toNat ≤ 122 := h2.2
      exact ⟨by omega, by omega⟩
    · have ha : 48 ≤ c.toNat := h3.1
      have hz : c.toNat ≤ 57 := h3.2
      exact ⟨by omega, by omega⟩
    · subst h4; decide
    · subst h5; decide
    · subst h6; decide
    · subst h7; decide
    · subst h8; decide
    · subst h9; decide
  exact ⟨hq, hbs, hnl, hcr, hctrl⟩

theorem pairwise_lt_unique {α : Type} [LT α]
    (lt_irrefl : ∀ x : α, ¬ x < x)
    (lt_asymm : ∀ x y : α, x < y → ¬ y < x)
    {xs ys : List α}
    (hx : xs.Pairwise (· < ·))
    (hy : ys.Pairwise (· < ·))
    (heq : ∀ a, a ∈ xs ↔ a ∈ ys) : xs = ys := by
  induction xs generalizing ys with
  | nil =>
    cases ys with
    | nil => rfl
    | cons y ys' => exact absurd ((heq y).mpr List.mem_cons_self) List.not_mem_nil
  | cons x xs' ih =>
    cases ys with
    | nil => exact absurd ((heq x).mp List.mem_cons_self) List.not_mem_nil
    | cons y ys' =>
      have ⟨hxHead, hxTail⟩ := List.pairwise_cons.mp hx
      have ⟨hyHead, hyTail⟩ := List.pairwise_cons.mp hy
      have hxy : x = y := by
        have hxIn : x ∈ y :: ys' := (heq x).mp List.mem_cons_self
        have hyIn : y ∈ x :: xs' := (heq y).mpr List.mem_cons_self
        rcases List.mem_cons.mp hxIn with rfl | hxTailY
        · rfl
        · rcases List.mem_cons.mp hyIn with rfl | hyTailX
          · rfl
          · exact absurd (hxHead y hyTailX) (lt_asymm y x (hyHead x hxTailY))
      subst hxy
      congr 1
      apply ih hxTail hyTail
      intro a
      constructor
      · intro ha
        have hne : x ≠ a := fun h => lt_irrefl x (h ▸ hxHead a ha)
        have hmem := (heq a).mp (List.mem_cons_of_mem x ha)
        rcases List.mem_cons.mp hmem with rfl | hrest
        · exact absurd rfl hne
        · exact hrest
      · intro ha
        have hne : x ≠ a := fun h => lt_irrefl x (h ▸ hyHead a ha)
        have hmem := (heq a).mpr (List.mem_cons_of_mem x ha)
        rcases List.mem_cons.mp hmem with rfl | hrest
        · exact absurd rfl hne
        · exact hrest

theorem list_prod_ext {α β : Type} {ps qs : List (α × β)}
    (hfst : ps.map Prod.fst = qs.map Prod.fst)
    (hsnd : ps.map Prod.snd = qs.map Prod.snd) : ps = qs := by
  induction ps generalizing qs with
  | nil =>
    cases qs with
    | nil => rfl
    | cons _ _ => simp at hfst
  | cons p ps' ih =>
    cases qs with
    | nil => simp at hfst
    | cons q qs' =>
      simp only [List.map_cons, List.cons.injEq] at hfst hsnd
      cases p
      cases q
      simp only at hfst hsnd
      rw [hfst.1, hsnd.1, ih hfst.2 hsnd.2]

theorem string_lt_irrefl (a : String) : ¬ a < a :=
  Std.Irrefl.irrefl a

theorem string_lt_asymm (a b : String) (h : a < b) : ¬ b < a :=
  Std.Asymm.asymm a b h

theorem ordinalCompressSpec_unique {xs : List String} {ps qs : List (String × Nat)}
    (hp : OrdinalCompressSpec xs ps) (hq : OrdinalCompressSpec xs qs) : ps = qs := by
  have hfst : ps.map Prod.fst = qs.map Prod.fst :=
    pairwise_lt_unique string_lt_irrefl string_lt_asymm hp.1 hq.1
      (fun a => (hp.2.1 a).symm.trans (hq.2.1 a))
  have hlen : ps.length = qs.length := by
    have := congrArg List.length hfst
    simpa using this
  have hsnd : ps.map Prod.snd = qs.map Prod.snd := by
    rw [hp.2.2, hq.2.2, hlen]
  exact list_prod_ext hfst hsnd

theorem tickCompressSpec_unique {xs : List Nat} {ps qs : List (Nat × Nat)}
    (hp : TickCompressSpec xs ps) (hq : TickCompressSpec xs qs) : ps = qs := by
  have hfst : ps.map Prod.fst = qs.map Prod.fst :=
    pairwise_lt_unique Nat.lt_irrefl (fun _ _ => Nat.lt_asymm) hp.1 hq.1
      (fun a => (hp.2.1 a).symm.trans (hq.2.1 a))
  have hlen : ps.length = qs.length := by
    have := congrArg List.length hfst
    simpa using this
  have hsnd : ps.map Prod.snd = qs.map Prod.snd := by
    rw [hp.2.2, hq.2.2, hlen]
  exact list_prod_ext hfst hsnd

theorem mem_zip_range'_lt {α : Type} [LT α]
    (lt_irrefl : ∀ x : α, ¬ x < x)
    (lt_asymm : ∀ x y : α, x < y → ¬ y < x)
    {ps : List (α × Nat)} {start : Nat}
    (hsort : (ps.map Prod.fst).Pairwise (· < ·))
    (hids : ps.map Prod.snd = List.range' start ps.length)
    {a b : α} {ia ib : Nat}
    (ha : (a, ia) ∈ ps) (hb : (b, ib) ∈ ps) :
    ia < ib ↔ a < b := by
  induction ps generalizing start with
  | nil => exact nomatch ha
  | cons p ps' ih =>
    cases p with
    | mk pk pi =>
      simp only [List.map_cons, List.length_cons, List.range'_succ, List.cons.injEq] at hids
      have ⟨hhead, htail⟩ := List.pairwise_cons.mp hsort
      have hpi : pi = start := hids.1
      have hmemIds : ∀ x ix, (x, ix) ∈ ps' → pi < ix := by
        intro x ix hmem
        have hix : ix ∈ ps'.map Prod.snd := List.mem_map.mpr ⟨(x, ix), hmem, rfl⟩
        rw [hids.2, List.mem_range'] at hix
        omega
      rcases List.mem_cons.mp ha with haEq | haTail <;>
        rcases List.mem_cons.mp hb with hbEq | hbTail
      · have ⟨ha1, ha2⟩ := Prod.mk.inj haEq
        have ⟨hb1, hb2⟩ := Prod.mk.inj hbEq
        subst ha1 ha2 hb1 hb2
        exact ⟨fun h => absurd h (Nat.lt_irrefl _), fun h => absurd h (lt_irrefl _)⟩
      · have ⟨ha1, ha2⟩ := Prod.mk.inj haEq
        have hltId : ia < ib := by rw [ha2]; exact hmemIds b ib hbTail
        have hltKey : a < b := by rw [ha1]; exact hhead b (List.mem_map.mpr ⟨(b, ib), hbTail, rfl⟩)
        exact ⟨fun _ => hltKey, fun _ => hltId⟩
      · have ⟨hb1, hb2⟩ := Prod.mk.inj hbEq
        have hltId : ib < ia := by rw [hb2]; exact hmemIds a ia haTail
        have hltKey : b < a := by rw [hb1]; exact hhead a (List.mem_map.mpr ⟨(a, ia), haTail, rfl⟩)
        exact ⟨fun h => absurd h (Nat.lt_asymm hltId), fun h => absurd h (lt_asymm b a hltKey)⟩
      · exact ih htail hids.2 haTail hbTail

theorem ordinalCompress_order_preserving {xs : List String} {ps : List (String × Nat)}
    (h : OrdinalCompressSpec xs ps) {a b : String} {ia ib : Nat}
    (ha : (a, ia) ∈ ps) (hb : (b, ib) ∈ ps) : ia < ib ↔ a < b :=
  mem_zip_range'_lt string_lt_irrefl string_lt_asymm h.1 h.2.2 ha hb

theorem tickCompress_order_preserving {xs : List Nat} {ps : List (Nat × Nat)}
    (h : TickCompressSpec xs ps) {a b : Nat} {ia ib : Nat}
    (ha : (a, ia) ∈ ps) (hb : (b, ib) ∈ ps) : ia < ib ↔ a < b :=
  mem_zip_range'_lt Nat.lt_irrefl (fun _ _ => Nat.lt_asymm) h.1 h.2.2 ha hb

theorem assumedVersionSpec_unique {h : List (Nat × Nat × Bool × Nat)}
    {aVal aRawTicks : Nat} {aIsDel : Bool} {mismatchVer o₁ o₂ : Nat}
    (h₁ : AssumedVersionSpec h aVal aRawTicks aIsDel mismatchVer o₁)
    (h₂ : AssumedVersionSpec h aVal aRawTicks aIsDel mismatchVer o₂) : o₁ = o₂ := by
  unfold AssumedVersionSpec at h₁ h₂
  cases hfind : h.reverse.find? (exactHistoryMatch aVal aRawTicks aIsDel) with
  | some e =>
    rw [hfind] at h₁ h₂
    exact h₁.trans h₂.symm
  | none =>
    rw [hfind] at h₁ h₂
    by_cases hmod : aRawTicks % 10000 = 0
    · simp only [hmod, ↓reduceIte] at h₁ h₂
      cases hms : h.reverse.find? (msHistoryMatch aVal aRawTicks aIsDel) with
      | some e =>
        rw [hms] at h₁ h₂
        exact h₁.trans h₂.symm
      | none =>
        rw [hms] at h₁ h₂
        exact h₁.trans h₂.symm
    · simp only [hmod, ↓reduceIte] at h₁ h₂
      exact h₁.trans h₂.symm

theorem assumedVersion_exact_priority {h : List (Nat × Nat × Bool × Nat)}
    {aVal aRawTicks : Nat} {aIsDel : Bool} {mismatchVer out : Nat}
    {e : Nat × Nat × Bool × Nat}
    (hfind : h.reverse.find? (exactHistoryMatch aVal aRawTicks aIsDel) = some e)
    (hspec : AssumedVersionSpec h aVal aRawTicks aIsDel mismatchVer out) :
    out = e.2.2.2 := by
  unfold AssumedVersionSpec at hspec
  rw [hfind] at hspec
  exact hspec

theorem assumedVersion_no_subms_fallback {h : List (Nat × Nat × Bool × Nat)}
    {aVal aRawTicks : Nat} {aIsDel : Bool} {mismatchVer out : Nat}
    (hnone : h.reverse.find? (exactHistoryMatch aVal aRawTicks aIsDel) = none)
    (hsub : aRawTicks % 10000 ≠ 0)
    (hspec : AssumedVersionSpec h aVal aRawTicks aIsDel mismatchVer out) :
    out = mismatchVer := by
  unfold AssumedVersionSpec at hspec
  rw [hnone] at hspec
  simp only [hsub, ↓reduceIte] at hspec
  exact hspec

end RxDBVerifySpecification.Spec
