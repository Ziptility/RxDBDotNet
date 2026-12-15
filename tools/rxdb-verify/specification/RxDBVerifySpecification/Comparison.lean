module

public import RxDBVerifySpecification.Adequacy
public import RxDBVerifySpecification.BlindSecondModel

public section

namespace RxDBVerifySpecification.Comparison

open LeanIntent RxDBVerifySpecification.Healthy RxDBVerifySpecification.Spec
  RxDBVerifySpecification.Records RxDBVerifySpecification.Adequacy
  RxDBVerifySpecification.BlindSecondModel

private theorem blindIso_isLeapYear_eq (y : Nat) :
    BlindIso8601.isLeapYear y = Healthy.isLeapYear y := by
  unfold BlindIso8601.isLeapYear Healthy.isLeapYear
  cases h4 : (y % 4 == 0) <;> cases h100 : (y % 100 == 0) <;> cases h400 : (y % 400 == 0)
  · rfl
  · exfalso
    have h4' : y % 4 ≠ 0 := by simpa [beq_eq_false_iff_ne] using h4
    have h400' : y % 400 = 0 := by simpa [beq_iff_eq] using h400
    omega
  · simp [bne, h100]
  · exfalso
    have h4' : y % 4 ≠ 0 := by simpa [beq_eq_false_iff_ne] using h4
    have h400' : y % 400 = 0 := by simpa [beq_iff_eq] using h400
    omega
  · simp [bne, h100]
  · simp [bne, h100]
  · simp [bne, h100]
  · simp [bne, h100]

private theorem blindIso_daysInMonth_eq (y m : Nat) :
    BlindIso8601.daysInMonth y m = Healthy.daysInMonth y m := by
  have hleap := blindIso_isLeapYear_eq y
  unfold BlindIso8601.daysInMonth Healthy.daysInMonth
  cases m with
  | zero => rfl
  | succ m =>
    cases m with
    | zero => rfl
    | succ m =>
      cases m with
      | zero => simp [hleap]
      | succ m =>
        cases m with
        | zero => rfl
        | succ m =>
          cases m with
          | zero => rfl
          | succ m =>
            cases m with
            | zero => rfl
            | succ m =>
              cases m with
              | zero => rfl
              | succ m =>
                cases m with
                | zero => rfl
                | succ m =>
                  cases m with
                  | zero => rfl
                  | succ m =>
                    cases m with
                    | zero => rfl
                    | succ m =>
                      cases m with
                      | zero => rfl
                      | succ m =>
                        cases m with
                        | zero => rfl
                        | succ m =>
                          cases m with
                          | zero => rfl
                          | succ _ => rfl

private theorem blindIso_daysBeforeMonth_eq (y m : Nat) (hm : 1 ≤ m ∧ m ≤ 12) :
    BlindIso8601.daysBeforeMonth y m = Healthy.daysBeforeMonth y m := by
  have hleap := blindIso_isLeapYear_eq y
  rcases hm with ⟨h1, h12⟩
  match m, h1, h12 with
  | 1, _, _ => rfl
  | 2, _, _ => rfl
  | 3, _, _ => simp [BlindIso8601.daysBeforeMonth, BlindIso8601.daysInMonth, Healthy.daysBeforeMonth, hleap]; cases Healthy.isLeapYear y <;> decide
  | 4, _, _ => simp [BlindIso8601.daysBeforeMonth, BlindIso8601.daysInMonth, Healthy.daysBeforeMonth, hleap]; cases Healthy.isLeapYear y <;> decide
  | 5, _, _ => simp [BlindIso8601.daysBeforeMonth, BlindIso8601.daysInMonth, Healthy.daysBeforeMonth, hleap]; cases Healthy.isLeapYear y <;> decide
  | 6, _, _ => simp [BlindIso8601.daysBeforeMonth, BlindIso8601.daysInMonth, Healthy.daysBeforeMonth, hleap]; cases Healthy.isLeapYear y <;> decide
  | 7, _, _ => simp [BlindIso8601.daysBeforeMonth, BlindIso8601.daysInMonth, Healthy.daysBeforeMonth, hleap]; cases Healthy.isLeapYear y <;> decide
  | 8, _, _ => simp [BlindIso8601.daysBeforeMonth, BlindIso8601.daysInMonth, Healthy.daysBeforeMonth, hleap]; cases Healthy.isLeapYear y <;> decide
  | 9, _, _ => simp [BlindIso8601.daysBeforeMonth, BlindIso8601.daysInMonth, Healthy.daysBeforeMonth, hleap]; cases Healthy.isLeapYear y <;> decide
  | 10, _, _ => simp [BlindIso8601.daysBeforeMonth, BlindIso8601.daysInMonth, Healthy.daysBeforeMonth, hleap]; cases Healthy.isLeapYear y <;> decide
  | 11, _, _ => simp [BlindIso8601.daysBeforeMonth, BlindIso8601.daysInMonth, Healthy.daysBeforeMonth, hleap]; cases Healthy.isLeapYear y <;> decide
  | 12, _, _ => simp [BlindIso8601.daysBeforeMonth, BlindIso8601.daysInMonth, Healthy.daysBeforeMonth, hleap]; cases Healthy.isLeapYear y <;> decide

private theorem blindIso_digitStr_eq {d : Nat} (hd : d < 10) :
    BlindIso8601.digitStr d = String.ofList [digitChar d] := by
  match d, hd with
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

private theorem blindIso_pad2_eq {n : Nat} (hn : n < 100) :
    BlindIso8601.pad2 n = String.ofList (formatFixedDigits 2 n) := by
  have h1 : n / 10 < 10 := by omega
  have h2 : n % 10 < 10 := Nat.mod_lt n (by decide)
  have h3 : n / 10 % 10 = n / 10 := Nat.mod_eq_of_lt h1
  unfold BlindIso8601.pad2
  rw [blindIso_digitStr_eq h1, blindIso_digitStr_eq h2]
  simp [formatFixedDigits, h3]

private theorem blindIso_pad4_eq {n : Nat} (hn : n < 10000) :
    BlindIso8601.pad4 n = String.ofList (formatFixedDigits 4 n) := by
  have hhi : n / 100 < 100 := by omega
  have hlo : n % 100 < 100 := Nat.mod_lt n (by decide)
  unfold BlindIso8601.pad4
  rw [blindIso_pad2_eq hhi, blindIso_pad2_eq hlo]
  have hd1 : n / 10 / 10 / 10 % 10 = n / 100 / 10 % 10 := by omega
  have hd2 : n / 10 / 10 % 10 = n / 100 % 10 := by omega
  have hd3 : n / 10 % 10 = n % 100 / 10 % 10 := by omega
  have hd4 : n % 10 = n % 100 % 10 := by omega
  rw [← String.ofList_append]
  simp only [formatFixedDigits, hd1, hd2, hd3, hd4, List.cons_append, List.nil_append]

private theorem blindIso_digitsStr_eq : {ds : List Nat} → (∀ d ∈ ds, d < 10) →
    BlindIso8601.digitsStr ds = String.ofList (ds.map digitChar)
  | [], _ => rfl
  | d :: ds, hall => by
    have hd : d < 10 := hall d List.mem_cons_self
    have ih := blindIso_digitsStr_eq (fun x hx => hall x (List.mem_cons_of_mem d hx))
    simp only [BlindIso8601.digitsStr, List.map_cons, blindIso_digitStr_eq hd, ih]
    rw [← String.ofList_append]
    rfl

private theorem blindIso_fracTicksGo_eq (acc : Nat) (rem : Nat) : (ds : List Nat) →
    ds.length ≤ rem →
    fracTicksGo acc rem ds = acc * 10 ^ rem + BlindIso8601.digitsVal ds * 10 ^ (rem - ds.length)
  | [], _ => by simp [fracTicksGo, BlindIso8601.digitsVal]
  | d :: ds, hlen => by
    cases rem with
    | zero => simp at hlen
    | succ r =>
      have hds : ds.length ≤ r := by simp at hlen; omega
      have ih := blindIso_fracTicksGo_eq (acc * 10 + d) r ds hds
      simp only [fracTicksGo, BlindIso8601.digitsVal, List.length_cons, ih]
      have hpow1 : 10 ^ (r + 1) = 10 * 10 ^ r := by rw [Nat.pow_succ, Nat.mul_comm]
      have hpow2 : ds.length + (r - ds.length) = r := by omega
      have hpow3 : 10 ^ ds.length * 10 ^ (r - ds.length) = 10 ^ r := by
        rw [← Nat.pow_add, hpow2]
      have hsub : r + 1 - (ds.length + 1) = r - ds.length := by omega
      rw [hsub, hpow1, Nat.add_mul, Nat.add_mul, Nat.mul_assoc acc 10 (10 ^ r),
        Nat.mul_assoc d (10 ^ ds.length) (10 ^ (r - ds.length)), hpow3]
      omega

private theorem blindIso_fracTicks_lt (o : Option (List Nat)) (hv : BlindIso8601.ValidFraction o) :
    BlindIso8601.fracTicks o < 10000000 := by
  cases o with
  | none => decide
  | some ds =>
    have hval : ∀ l : List Nat, (∀ d ∈ l, d ≤ 9) → BlindIso8601.digitsVal l < 10 ^ l.length := by
      intro l
      induction l with
      | nil => intro _; decide
      | cons d rest ih =>
        intro hall
        have hd : d ≤ 9 := hall d List.mem_cons_self
        have hrest := ih (fun x hx => hall x (List.mem_cons_of_mem d hx))
        simp only [BlindIso8601.digitsVal, List.length_cons, Nat.pow_succ]
        have hmul : d * 10 ^ rest.length ≤ 9 * 10 ^ rest.length := Nat.mul_le_mul_right _ hd
        omega
    have hlt := hval ds hv.2.2
    have hlen : ds.length ≤ 7 := hv.2.1
    have hpow : 10 ^ ds.length * 10 ^ (7 - ds.length) = 10000000 := by
      rw [← Nat.pow_add, show ds.length + (7 - ds.length) = 7 by omega]
    have hpos : 0 < 10 ^ (7 - ds.length) := Nat.pow_pos (by decide)
    have hmul := Nat.mul_lt_mul_of_pos_right hlt hpos
    dsimp only [BlindIso8601.fracTicks]
    omega

private theorem blindIso_formatFrac_eq (o : Option (List Nat)) (hfrac : BlindIso8601.ValidFraction o) :
    String.ofList (match (match o with | none => [] | some ds => ds) with
      | [] => []
      | ds => '.' :: ds.map digitChar) =
    BlindIso8601.formatFrac o := by
  cases o with
  | none => rfl
  | some ds =>
    cases ds with
    | nil => simp [BlindIso8601.ValidFraction] at hfrac
    | cons d rest =>
      simp only [BlindIso8601.formatFrac]
      have hds := blindIso_digitsStr_eq (ds := d :: rest) (fun x hx => by have := hfrac.2.2 x hx; omega)
      rw [hds]
      change String.ofList (['.'] ++ (d :: rest).map digitChar) = _
      rw [String.ofList_append]

private def tzToOffset : BlindIso8601.TzDesignator → IsoOffset
  | .utcUpper => .utc true
  | .utcLower => .utc false
  | .offset neg h m => .signed (!neg) h m

private theorem tzToOffset_valid (tz : BlindIso8601.TzDesignator) (htz : BlindIso8601.ValidTz tz) :
    (tzToOffset tz).valid := by
  cases tz with
  | utcUpper => trivial
  | utcLower => trivial
  | offset neg h m =>
    have ⟨hm_lt, hh_le⟩ := htz
    exact ⟨by omega, by omega⟩

private theorem blindIso_formatTz_eq (tz : BlindIso8601.TzDesignator) (htz : BlindIso8601.ValidTz tz) :
    String.ofList (tzToOffset tz).formatChars =
    BlindIso8601.formatTz tz := by
  cases tz with
  | utcUpper => rfl
  | utcLower => rfl
  | offset neg h m =>
    have ⟨hm_lt, hh_le⟩ := htz
    have hh : h < 100 := by omega
    have hm : m < 100 := by omega
    cases neg <;> simp only [tzToOffset, IsoOffset.formatChars, BlindIso8601.formatTz,
      blindIso_pad2_eq hh, blindIso_pad2_eq hm, Bool.not_false, Bool.not_true, ↓reduceIte]
    · change String.ofList (['+'] ++ formatFixedDigits 2 h ++ [':'] ++ formatFixedDigits 2 m) = _
      simp only [String.ofList_append]; rfl
    · change String.ofList (['-'] ++ formatFixedDigits 2 h ++ [':'] ++ formatFixedDigits 2 m) = _
      simp only [String.ofList_append]

private theorem blindIso_toCalendarInstant (ts : BlindIso8601.IsoTimestamp)
    (hsyn : BlindIso8601.ValidSyntax ts) (hrange : BlindIso8601.InUtcRange (BlindIso8601.utcTicksInt ts)) :
    ∃ inst : CalendarInstant,
      inst.upperT = true ∧
      inst.format = BlindIso8601.formatTimestamp ts ∧
      Int.ofNat inst.utcTicks = BlindIso8601.utcTicksInt ts := by
  have ⟨hdate, htime, hfrac, htz⟩ := hsyn
  have ⟨hy1, hy2, hm1, hm2, hd1, hd2⟩ := hdate
  have ⟨hhr, hmi, hse⟩ := htime
  let off : IsoOffset := tzToOffset ts.tz
  let fr : List Nat := match ts.fracDigits with
    | none => []
    | some ds => ds
  have hday : ts.day ≤ Healthy.daysInMonth ts.year ts.month := by
    rw [← blindIso_daysInMonth_eq]; exact hd2
  have hfracLen : fr.length ≤ 7 := by
    cases hf : ts.fracDigits with
    | none => simp [fr, hf]
    | some ds => rw [hf] at hfrac; simp [fr, hf, hfrac.2.1]
  have hfracDig : ∀ d ∈ fr, d < 10 := by
    cases hf : ts.fracDigits with
    | none => intro _ h; simp [fr, hf] at h
    | some ds =>
      rw [hf] at hfrac
      intro d hd
      simp [fr, hf] at hd
      have := hfrac.2.2 d hd
      omega
  have hoffValid : off.valid := tzToOffset_valid ts.tz htz
  have hdbm : BlindIso8601.daysBeforeMonth ts.year ts.month = Healthy.daysBeforeMonth ts.year ts.month :=
    blindIso_daysBeforeMonth_eq ts.year ts.month ⟨hm1, hm2⟩
  have hfrEq : fracDigitsToTicks fr = BlindIso8601.fracTicks ts.fracDigits := by
    cases hf : ts.fracDigits with
    | none => simp [fr, hf, fracDigitsToTicks, fracTicksGo, BlindIso8601.fracTicks]
    | some ds =>
      rw [hf] at hfrac
      simp only [fr, hf, fracDigitsToTicks, BlindIso8601.fracTicks]
      have h := blindIso_fracTicksGo_eq 0 7 ds hfrac.2.1
      simpa using h
  have hfrLt : BlindIso8601.fracTicks ts.fracDigits < 10000000 :=
    blindIso_fracTicks_lt ts.fracDigits hfrac
  have hlocalSec :
      let localSec : Int :=
        Int.ofNat ((Healthy.daysBeforeYear ts.year + Healthy.daysBeforeMonth ts.year ts.month + (ts.day - 1)) * 86400 +
          ts.hour * 3600 + ts.minute * 60 + ts.second)
      BlindIso8601.utcTicksInt ts =
        (localSec - off.offsetSeconds) * 10000000 + Int.ofNat (BlindIso8601.fracTicks ts.fracDigits) := by
    have hoffSec : BlindIso8601.tzOffsetTicks ts.tz = off.offsetSeconds * 10000000 := by
      cases htzC : ts.tz with
      | utcUpper => simp [off, tzToOffset, htzC, BlindIso8601.tzOffsetTicks, IsoOffset.offsetSeconds]
      | utcLower => simp [off, tzToOffset, htzC, BlindIso8601.tzOffsetTicks, IsoOffset.offsetSeconds]
      | offset neg h m =>
        cases neg <;> simp [off, tzToOffset, htzC, BlindIso8601.tzOffsetTicks, IsoOffset.offsetSeconds,
          BlindIso8601.ticksPerMinute, BlindIso8601.ticksPerSecond] <;> omega
    have hloc : BlindIso8601.localTicks ts =
        ((Healthy.daysBeforeYear ts.year + Healthy.daysBeforeMonth ts.year ts.month + (ts.day - 1)) * 86400 +
          ts.hour * 3600 + ts.minute * 60 + ts.second) * 10000000 + BlindIso8601.fracTicks ts.fracDigits := by
      unfold BlindIso8601.localTicks BlindIso8601.totalDays BlindIso8601.daysBeforeYear
        Healthy.daysBeforeYear BlindIso8601.ticksPerDay BlindIso8601.ticksPerHour
        BlindIso8601.ticksPerMinute BlindIso8601.ticksPerSecond
      rw [hdbm]
      omega
    dsimp only
    unfold BlindIso8601.utcTicksInt
    rw [hloc, hoffSec]
    simp only [Int.ofNat_eq_natCast, Int.natCast_add, Int.natCast_mul]
    omega
  have hutcrange :
      let localSec : Int :=
        Int.ofNat ((Healthy.daysBeforeYear ts.year + Healthy.daysBeforeMonth ts.year ts.month + (ts.day - 1)) * 86400 +
          ts.hour * 3600 + ts.minute * 60 + ts.second)
      let utcSec : Int := localSec - off.offsetSeconds
      0 ≤ utcSec ∧ utcSec ≤ Int.ofNat Healthy.maxUtcSeconds := by
    dsimp only
    have ⟨hlo, hhi⟩ := hrange
    rw [hlocalSec] at hlo hhi
    have hfrLo : (0 : Int) ≤ Int.ofNat (BlindIso8601.fracTicks ts.fracDigits) := Int.natCast_nonneg _
    have hfrHi : Int.ofNat (BlindIso8601.fracTicks ts.fracDigits) < 10000000 := Int.ofNat_lt.mpr hfrLt
    have hmaxT : Int.ofNat BlindIso8601.maxUtcTicks = 3155378975999999999 := rfl
    have hmaxS : Int.ofNat Healthy.maxUtcSeconds = 315537897599 := rfl
    rw [hmaxT] at hhi
    rw [hmaxS]
    omega
  let inst : CalendarInstant :=
    { year := ts.year
      month := ts.month
      day := ts.day
      upperT := true
      hour := ts.hour
      minute := ts.minute
      second := ts.second
      fracDigits := fr
      offset := off
      yearValid := ⟨hy1, hy2⟩
      monthValid := ⟨hm1, hm2⟩
      dayValid := ⟨hd1, hday⟩
      hourValid := by omega
      minuteValid := by omega
      secondValid := by omega
      fracLenValid := hfracLen
      fracDigitsValid := hfracDig
      offsetValid := hoffValid
      utcInRange := hutcrange }
  refine ⟨inst, rfl, ?_, ?_⟩
  · have hfmtFrac := blindIso_formatFrac_eq ts.fracDigits hfrac
    have hfmtOff : String.ofList off.formatChars = BlindIso8601.formatTz ts.tz :=
      blindIso_formatTz_eq ts.tz htz
    have h1 := blindIso_pad4_eq (n := ts.year) (by omega)
    have h2 := blindIso_pad2_eq (n := ts.month) (by omega)
    have h3 := blindIso_pad2_eq (n := ts.day) (by have := daysInMonth_le_31 ts.year ts.month; omega)
    have h4 := blindIso_pad2_eq (n := ts.hour) (by omega)
    have h5 := blindIso_pad2_eq (n := ts.minute) (by omega)
    have h6 := blindIso_pad2_eq (n := ts.second) (by omega)
    unfold CalendarInstant.format CalendarInstant.formatChars BlindIso8601.formatTimestamp
    simp only [String.ofList_append]
    have hinstY : inst.year = ts.year := rfl
    have hinstM : inst.month = ts.month := rfl
    have hinstD : inst.day = ts.day := rfl
    have hinstT : inst.upperT = true := rfl
    have hinstH : inst.hour = ts.hour := rfl
    have hinstMi : inst.minute = ts.minute := rfl
    have hinstS : inst.second = ts.second := rfl
    have hinstF : inst.fracDigits = fr := rfl
    have hinstO : inst.offset = off := rfl
    rw [hinstY, hinstM, hinstD, hinstT, hinstH, hinstMi, hinstS, hinstF, hinstO]
    dsimp only [fr]
    rw [← h1, ← h2, ← h3, ← h4, ← h5, ← h6, hfmtOff]
    simp only [↓reduceIte]
    have hfracEq' :
        String.ofList (match (match ts.fracDigits with | none => [] | some ds => ds) with
          | [] => []
          | ds => '.' :: ds.map digitChar) = BlindIso8601.formatFrac ts.fracDigits :=
      hfmtFrac
    exact congrArg (· ++ BlindIso8601.formatTz ts.tz)
      (congrArg (BlindIso8601.pad4 ts.year ++ "-" ++ BlindIso8601.pad2 ts.month ++ "-" ++
        BlindIso8601.pad2 ts.day ++ "T" ++ BlindIso8601.pad2 ts.hour ++ ":" ++
        BlindIso8601.pad2 ts.minute ++ ":" ++ BlindIso8601.pad2 ts.second ++ ·) hfracEq')
  · have hsec : Int.ofNat inst.utcSeconds =
        Int.ofNat ((Healthy.daysBeforeYear ts.year + Healthy.daysBeforeMonth ts.year ts.month + (ts.day - 1)) * 86400 +
          ts.hour * 3600 + ts.minute * 60 + ts.second) - off.offsetSeconds := by
      unfold CalendarInstant.utcSeconds
      exact Int.toNat_of_nonneg hutcrange.1
    unfold CalendarInstant.utcTicks
    rw [hlocalSec, ← hsec, hfrEq]
    simp only [Int.ofNat_eq_natCast, Int.natCast_add, Int.natCast_mul]
    omega

private theorem blindIso_format_char10 (ts : BlindIso8601.IsoTimestamp) :
    (BlindIso8601.formatTimestamp ts).toList[10]? = some 'T' := by
  have hlen1 : ∀ d, (BlindIso8601.digitStr d).toList.length = 1 := by
    intro d
    unfold BlindIso8601.digitStr
    split <;> rfl
  have hlen2 : ∀ n, (BlindIso8601.pad2 n).toList.length = 2 := by
    intro n
    simp only [BlindIso8601.pad2, String.toList_append, List.length_append, hlen1]
  have hlen4 : ∀ n, (BlindIso8601.pad4 n).toList.length = 4 := by
    intro n
    simp only [BlindIso8601.pad4, String.toList_append, List.length_append, hlen2]
  unfold BlindIso8601.formatTimestamp
  simp only [String.toList_append, List.append_assoc]
  have hpLen : ((BlindIso8601.pad4 ts.year).toList ++
      ("-".toList ++ ((BlindIso8601.pad2 ts.month).toList ++
      ("-".toList ++ (BlindIso8601.pad2 ts.day).toList)))).length = 10 := by
    simp only [List.length_append, hlen4, hlen2]
    decide
  have hEq :
      (BlindIso8601.pad4 ts.year).toList ++
      ("-".toList ++ ((BlindIso8601.pad2 ts.month).toList ++
      ("-".toList ++ ((BlindIso8601.pad2 ts.day).toList ++
      ("T".toList ++ ((BlindIso8601.pad2 ts.hour).toList ++
      (":".toList ++ ((BlindIso8601.pad2 ts.minute).toList ++
      (":".toList ++ ((BlindIso8601.pad2 ts.second).toList ++
      ((BlindIso8601.formatFrac ts.fracDigits).toList ++
        (BlindIso8601.formatTz ts.tz).toList))))))))))) =
      ((BlindIso8601.pad4 ts.year).toList ++
      ("-".toList ++ ((BlindIso8601.pad2 ts.month).toList ++
      ("-".toList ++ (BlindIso8601.pad2 ts.day).toList)))) ++
      ("T".toList ++ ((BlindIso8601.pad2 ts.hour).toList ++
      (":".toList ++ ((BlindIso8601.pad2 ts.minute).toList ++
      (":".toList ++ ((BlindIso8601.pad2 ts.second).toList ++
      ((BlindIso8601.formatFrac ts.fracDigits).toList ++
        (BlindIso8601.formatTz ts.tz).toList))))))) := by
    simp only [List.append_assoc]
  rw [hEq, List.getElem?_append_right (by omega), hpLen]
  rfl

private theorem lowerT_not_blindIso :
    ¬ BlindIso8601.ValidIso8601String "2026-01-01t00:00:00Z" := by
  rintro ⟨ts, _, _, hfmt, _⟩
  have h10 := blindIso_format_char10 ts
  rw [hfmt] at h10
  have hlow : "2026-01-01t00:00:00Z".toList[10]? = some 't' := by decide
  rw [hlow] at h10
  cases h10

private def lowerTInstant : CalendarInstant where
  year := 2026
  month := 1
  day := 1
  upperT := false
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

private theorem lowerTInstant_format : lowerTInstant.format = "2026-01-01t00:00:00Z" := rfl

theorem lowerT_instant_spec :
    ∃ inst : CalendarInstant, inst.format = "2026-01-01t00:00:00Z" ∧ inst.utcTicks = 639028224000000000 :=
  ⟨lowerTInstant, lowerTInstant_format, rfl⟩

noncomputable def iso8601ForwardWitness : String → Option Nat :=
  Classical.choose (Classical.axiomOfChoice iso8601Spec_exists)

theorem iso8601_forward_separates :
    iso8601Record.Meets iso8601ForwardWitness ∧
    ¬ BlindIso8601.blindIso8601Record.Meets iso8601ForwardWitness := by
  have hspec : ∀ s, Iso8601Spec s (iso8601ForwardWitness s) :=
    Classical.choose_spec (Classical.axiomOfChoice iso8601Spec_exists)
  refine ⟨⟨(fun _ h => nomatch h), fun p hp => ?_⟩, fun hblind => ?_⟩
  · rcases List.mem_cons.mp hp with rfl | hp
    · exact hspec
    · exact nomatch hp
  · have hrefuse := hblind.2
      { name := "refuses_invalid_or_out_of_range"
        holds := fun f => ∀ s, ¬ BlindIso8601.ValidIso8601String s → f s = none }
      (by simp [BlindIso8601.blindIso8601Record])
    have hnone : iso8601ForwardWitness "2026-01-01t00:00:00Z" = none :=
      hrefuse "2026-01-01t00:00:00Z" lowerT_not_blindIso
    have hsome : iso8601ForwardWitness "2026-01-01t00:00:00Z" = some lowerTInstant.utcTicks :=
      (hspec "2026-01-01t00:00:00Z" lowerTInstant.utcTicks).mpr ⟨lowerTInstant, lowerTInstant_format, rfl⟩
    rw [hnone] at hsome
    cases hsome

private theorem blindIso_valid_unique {ts₁ ts₂ : BlindIso8601.IsoTimestamp} {t₁ t₂ : Nat}
    (hs₁ : BlindIso8601.ValidSyntax ts₁) (hs₂ : BlindIso8601.ValidSyntax ts₂)
    (hfmt : BlindIso8601.formatTimestamp ts₁ = BlindIso8601.formatTimestamp ts₂)
    (ht₁ : BlindIso8601.ValidUtcTicks ts₁ t₁) (ht₂ : BlindIso8601.ValidUtcTicks ts₂ t₂) :
    t₁ = t₂ := by
  have hr₁ : BlindIso8601.InUtcRange (BlindIso8601.utcTicksInt ts₁) := by
    rw [← ht₁.1]; exact ⟨Int.natCast_nonneg _, Int.ofNat_le.mpr ht₁.2⟩
  have hr₂ : BlindIso8601.InUtcRange (BlindIso8601.utcTicksInt ts₂) := by
    rw [← ht₂.1]; exact ⟨Int.natCast_nonneg _, Int.ofNat_le.mpr ht₂.2⟩
  obtain ⟨i₁, _, hf₁, hu₁⟩ := blindIso_toCalendarInstant ts₁ hs₁ hr₁
  obtain ⟨i₂, _, hf₂, hu₂⟩ := blindIso_toCalendarInstant ts₂ hs₂ hr₂
  have hi : i₁ = i₂ := calendarInstant_format_inj (hf₁.trans (hfmt.trans hf₂.symm))
  subst hi
  have heq : Int.ofNat t₁ = Int.ofNat t₂ := ht₁.1.trans (hu₁.symm.trans (hu₂.trans ht₂.1.symm))
  exact Int.ofNat.inj heq

noncomputable def iso8601BackwardWitness (s : String) : Option Nat := by
  classical
  exact if h : BlindIso8601.ValidIso8601String s then
    some (Classical.choose (Classical.choose_spec h))
  else
    none

private theorem iso8601BackwardWitness_eq_some_iff (s : String) (t : Nat) :
    iso8601BackwardWitness s = some t ↔
      ∃ ts, BlindIso8601.ValidSyntax ts ∧ BlindIso8601.formatTimestamp ts = s ∧
        BlindIso8601.ValidUtcTicks ts t := by
  unfold iso8601BackwardWitness
  split
  · rename_i h
    have hsp := Classical.choose_spec (Classical.choose_spec h)
    constructor
    · intro heq
      have ht := Option.some.inj heq
      subst ht
      exact ⟨Classical.choose h, hsp⟩
    · rintro ⟨ts, hs, hfmt, ht⟩
      have heq := blindIso_valid_unique hsp.1 hs (hsp.2.1.trans hfmt.symm) hsp.2.2 ht
      exact congrArg some heq
  · rename_i h
    constructor
    · intro heq; cases heq
    · rintro ⟨ts, hs, hfmt, ht⟩
      exact absurd ⟨ts, t, hs, hfmt, ht⟩ h

private theorem blindIso_ms_div (ts : BlindIso8601.IsoTimestamp)
    (hms : BlindIso8601.MillisecondAligned ts.fracDigits)
    {t : Nat} (ht : BlindIso8601.ValidUtcTicks ts t) :
    t % BlindIso8601.ticksPerMillisecond = 0 := by
  have hfr : BlindIso8601.fracTicks ts.fracDigits % 10000 = 0 := by
    cases hf : ts.fracDigits with
    | none => decide
    | some ds =>
      rw [hf] at hms
      unfold BlindIso8601.MillisecondAligned at hms
      dsimp only [BlindIso8601.fracTicks]
      have hge : 4 ≤ 7 - ds.length := by omega
      have hpow : 10 ^ (7 - ds.length) = 10 ^ (7 - ds.length - 4) * 10000 := by
        rw [show 10000 = 10 ^ 4 by decide, ← Nat.pow_add, show 7 - ds.length - 4 + 4 = 7 - ds.length by omega]
      rw [hpow, ← Nat.mul_assoc]
      exact Nat.mul_mod_left _ 10000
  have htz : ∃ k : Int, BlindIso8601.tzOffsetTicks ts.tz = k * 10000 := by
    cases ts.tz with
    | utcUpper => exact ⟨0, rfl⟩
    | utcLower => exact ⟨0, rfl⟩
    | offset neg h m =>
      cases neg
      · exact ⟨Int.ofNat ((h * 60 + m) * 60000), by
          simp [BlindIso8601.tzOffsetTicks, BlindIso8601.ticksPerMinute, BlindIso8601.ticksPerSecond]; omega⟩
      · exact ⟨-Int.ofNat ((h * 60 + m) * 60000), by
          simp [BlindIso8601.tzOffsetTicks, BlindIso8601.ticksPerMinute, BlindIso8601.ticksPerSecond]; omega⟩
  obtain ⟨k, hk⟩ := htz
  have ⟨q, hq⟩ : ∃ q, BlindIso8601.fracTicks ts.fracDigits = q * 10000 :=
    ⟨BlindIso8601.fracTicks ts.fracDigits / 10000, by omega⟩
  have heq := ht.1
  unfold BlindIso8601.utcTicksInt BlindIso8601.localTicks BlindIso8601.ticksPerDay
    BlindIso8601.ticksPerHour BlindIso8601.ticksPerMinute BlindIso8601.ticksPerSecond at heq
  rw [hk, hq] at heq
  simp only [Int.ofNat_eq_natCast, Int.natCast_add, Int.natCast_mul] at heq
  unfold BlindIso8601.ticksPerMillisecond
  omega

private theorem blindIso_format_inj {ts ts' : BlindIso8601.IsoTimestamp}
    (hsyn : BlindIso8601.ValidSyntax ts) (hs' : BlindIso8601.ValidSyntax ts')
    (h1 : BlindIso8601.formatTimestamp ts = BlindIso8601.formatTimestamp ts') :
    ts = ts' := by
  have ⟨⟨hy1a, hy2a, hm1a, hm2a, _, hd2a⟩, ⟨hhra, hmia, hsea⟩, hfraca, htza⟩ := hsyn
  have ⟨⟨hy1b, hy2b, hm1b, hm2b, _, hd2b⟩, ⟨hhrb, hmib, hseb⟩, hfracb, htzb⟩ := hs'
  have hda : ts.day < 100 := by
    rw [blindIso_daysInMonth_eq] at hd2a; have := daysInMonth_le_31 ts.year ts.month; omega
  have hdb : ts'.day < 100 := by
    rw [blindIso_daysInMonth_eq] at hd2b; have := daysInMonth_le_31 ts'.year ts'.month; omega
  have hch := congrArg String.toList h1
  unfold BlindIso8601.formatTimestamp at hch
  rw [blindIso_pad4_eq (n := ts.year) (by omega), blindIso_pad4_eq (n := ts'.year) (by omega),
    blindIso_pad2_eq (n := ts.month) (by omega), blindIso_pad2_eq (n := ts'.month) (by omega),
    blindIso_pad2_eq hda, blindIso_pad2_eq hdb,
    blindIso_pad2_eq (n := ts.hour) (by omega), blindIso_pad2_eq (n := ts'.hour) (by omega),
    blindIso_pad2_eq (n := ts.minute) (by omega), blindIso_pad2_eq (n := ts'.minute) (by omega),
    blindIso_pad2_eq (n := ts.second) (by omega), blindIso_pad2_eq (n := ts'.second) (by omega)] at hch
  simp only [String.toList_append, String.toList_ofList, List.append_assoc] at hch
  change formatFixedDigits 4 ts.year ++ ('-' :: (formatFixedDigits 2 ts.month ++ ('-' :: (formatFixedDigits 2 ts.day ++
    ('T' :: (formatFixedDigits 2 ts.hour ++ (':' :: (formatFixedDigits 2 ts.minute ++ (':' :: (formatFixedDigits 2 ts.second ++
    ((BlindIso8601.formatFrac ts.fracDigits).toList ++ (BlindIso8601.formatTz ts.tz).toList))))))))))) =
    formatFixedDigits 4 ts'.year ++ ('-' :: (formatFixedDigits 2 ts'.month ++ ('-' :: (formatFixedDigits 2 ts'.day ++
    ('T' :: (formatFixedDigits 2 ts'.hour ++ (':' :: (formatFixedDigits 2 ts'.minute ++ (':' :: (formatFixedDigits 2 ts'.second ++
    ((BlindIso8601.formatFrac ts'.fracDigits).toList ++ (BlindIso8601.formatTz ts'.tz).toList))))))))))) at hch
  have ⟨hyL, r1⟩ := List.append_inj hch (by rw [formatFixedDigits_length, formatFixedDigits_length])
  have hy : ts.year = ts'.year := formatFixedDigits_inj 4 (by omega) (by omega) hyL
  have ⟨hmL, r2⟩ := List.append_inj (List.cons.inj r1).2 (by rw [formatFixedDigits_length, formatFixedDigits_length])
  have hm : ts.month = ts'.month := formatFixedDigits_inj 2 (by omega) (by omega) hmL
  have ⟨hdL, r3⟩ := List.append_inj (List.cons.inj r2).2 (by rw [formatFixedDigits_length, formatFixedDigits_length])
  have hd : ts.day = ts'.day := formatFixedDigits_inj 2 hda hdb hdL
  have ⟨hhrL, r4⟩ := List.append_inj (List.cons.inj r3).2 (by rw [formatFixedDigits_length, formatFixedDigits_length])
  have hhr : ts.hour = ts'.hour := formatFixedDigits_inj 2 (by omega) (by omega) hhrL
  have ⟨hmiL, r5⟩ := List.append_inj (List.cons.inj r4).2 (by rw [formatFixedDigits_length, formatFixedDigits_length])
  have hmi : ts.minute = ts'.minute := formatFixedDigits_inj 2 (by omega) (by omega) hmiL
  have ⟨hseL, htail⟩ := List.append_inj (List.cons.inj r5).2 (by rw [formatFixedDigits_length, formatFixedDigits_length])
  have hse : ts.second = ts'.second := formatFixedDigits_inj 2 (by omega) (by omega) hseL
  have htzL : ∀ tz, BlindIso8601.ValidTz tz → (BlindIso8601.formatTz tz).toList = (tzToOffset tz).formatChars := by
    intro tz hv
    have := congrArg String.toList (blindIso_formatTz_eq tz hv)
    simpa [String.toList_ofList] using this.symm
  rw [htzL ts.tz htza, htzL ts'.tz htzb] at htail
  have hft : ts.fracDigits = ts'.fracDigits ∧ (tzToOffset ts.tz).formatChars = (tzToOffset ts'.tz).formatChars := by
    cases hf1 : ts.fracDigits with
    | none =>
      cases hf2 : ts'.fracDigits with
      | none => exact ⟨rfl, by simpa [BlindIso8601.formatFrac, hf1, hf2] using htail⟩
      | some ds2 =>
        rw [hf2] at hfracb
        cases ds2 with
        | nil => simp [BlindIso8601.ValidFraction] at hfracb
        | cons d2 r2 =>
          simp only [BlindIso8601.formatFrac, hf1, hf2, String.toList_append] at htail
          obtain ⟨c, hc, hkind⟩ := offsetFormat_head (tzToOffset ts.tz)
          have htail' : (tzToOffset ts.tz).formatChars =
              '.' :: (BlindIso8601.digitsStr (d2 :: r2)).toList ++ (tzToOffset ts'.tz).formatChars := by
            simpa using htail
          rw [htail'] at hc
          simp only [List.cons_append, List.head?_cons, Option.some.injEq] at hc
          rcases hkind with h | h | h | h <;> rw [← hc] at h <;> cases h
    | some ds1 =>
      cases hf2 : ts'.fracDigits with
      | none =>
        rw [hf1] at hfraca
        cases ds1 with
        | nil => simp [BlindIso8601.ValidFraction] at hfraca
        | cons d1 r1 =>
          simp only [BlindIso8601.formatFrac, hf1, hf2, String.toList_append] at htail
          obtain ⟨c, hc, hkind⟩ := offsetFormat_head (tzToOffset ts'.tz)
          have htail' : '.' :: (BlindIso8601.digitsStr (d1 :: r1)).toList ++ (tzToOffset ts.tz).formatChars =
              (tzToOffset ts'.tz).formatChars := by
            simpa using htail
          rw [← htail'] at hc
          simp only [List.cons_append, List.head?_cons, Option.some.injEq] at hc
          rcases hkind with h | h | h | h <;> rw [← hc] at h <;> cases h
      | some ds2 =>
        rw [hf1] at hfraca; rw [hf2] at hfracb
        have hd1 := blindIso_digitsStr_eq (ds := ds1) (fun x hx => by have := hfraca.2.2 x hx; omega)
        have hd2 := blindIso_digitsStr_eq (ds := ds2) (fun x hx => by have := hfracb.2.2 x hx; omega)
        simp only [BlindIso8601.formatFrac, hf1, hf2, hd1, hd2, String.toList_append, String.toList_ofList] at htail
        have htail' : ds1.map digitChar ++ (tzToOffset ts.tz).formatChars =
            ds2.map digitChar ++ (tzToOffset ts'.tz).formatChars := by
          simpa [List.cons_append] using htail
        have ⟨hds, hoff⟩ := frac_and_offset_inj
          (fun x hx => by have := hfraca.2.2 x hx; omega)
          (fun x hx => by have := hfracb.2.2 x hx; omega)
          htail'
        exact ⟨congrArg some hds, hoff⟩
  have hoEq : tzToOffset ts.tz = tzToOffset ts'.tz :=
    offset_inj (tzToOffset_valid ts.tz htza) (tzToOffset_valid ts'.tz htzb) hft.2
  have htzSame : ts.tz = ts'.tz := by
    cases h1z : ts.tz <;> cases h2z : ts'.tz <;> simp [tzToOffset, h1z, h2z] at hoEq ⊢
    rename_i n1 h1' m1 n2 h2' m2
    exact ⟨by cases n1 <;> cases n2 <;> simp at hoEq ⊢, hoEq.2.1, hoEq.2.2⟩
  cases ts; cases ts'; simp only at hy hm hd hhr hmi hse hft htzSame
  rw [hy, hm, hd, hhr, hmi, hse, hft.1, htzSame]

theorem iso8601_backward_separates :
    BlindIso8601.blindIso8601Record.Meets iso8601BackwardWitness ∧
    ¬ iso8601Record.Meets iso8601BackwardWitness := by
  refine ⟨⟨(fun _ h => nomatch h), ?_⟩, fun hmine => ?_⟩
  · intro p hp
    simp only [BlindIso8601.blindIso8601Record, List.mem_cons, List.not_mem_nil, or_false] at hp
    rcases hp with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
    · intro ts ticks hsyn ht
      exact (iso8601BackwardWitness_eq_some_iff _ _).mpr ⟨ts, hsyn, rfl, ht⟩
    · intro s ticks hs
      exact (iso8601BackwardWitness_eq_some_iff s ticks).mp hs
    · intro s hinv
      unfold iso8601BackwardWitness
      split
      · rename_i h; exact absurd h hinv
      · rfl
    · intro ts hsyn hout
      unfold iso8601BackwardWitness
      split
      · rename_i h
        obtain ⟨ts', t', hs', hfmt', ht'⟩ := h
        have hr' : BlindIso8601.InUtcRange (BlindIso8601.utcTicksInt ts') := by
          rw [← ht'.1]; exact ⟨Int.natCast_nonneg _, Int.ofNat_le.mpr ht'.2⟩
        have heqTs : ts = ts' := blindIso_format_inj hsyn hs' hfmt'.symm
        rw [heqTs] at hout
        exact absurd hr' hout
      · rfl
    · constructor
      · refine (iso8601BackwardWitness_eq_some_iff _ _).mpr ?_
        refine ⟨⟨1, 1, 1, 0, 0, 0, none, .utcUpper⟩, ?_, rfl, ?_⟩
        · exact ⟨by simp [BlindIso8601.ValidDate, BlindIso8601.daysInMonth],
            by simp [BlindIso8601.ValidTime], trivial, trivial⟩
        · exact ⟨rfl, by simp [BlindIso8601.maxUtcTicks]⟩
      · refine (iso8601BackwardWitness_eq_some_iff _ _).mpr ?_
        refine ⟨⟨9999, 12, 31, 23, 59, 59, some [9, 9, 9, 9, 9, 9, 9], .utcUpper⟩, ?_, rfl, ?_⟩
        · refine ⟨by simp [BlindIso8601.ValidDate, BlindIso8601.daysInMonth],
            by simp [BlindIso8601.ValidTime], ⟨by decide, by decide, ?_⟩, trivial⟩
          intro d hd
          simp only [List.mem_cons, List.not_mem_nil, or_false] at hd
          rcases hd with rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> decide
        · exact ⟨rfl, by simp [BlindIso8601.maxUtcTicks]⟩
    · intro ts₁ ts₂ hs₁ hs₂ hr₁ heq
      have hr₂ : BlindIso8601.InUtcRange (BlindIso8601.utcTicksInt ts₂) := heq ▸ hr₁
      have ht₁ : BlindIso8601.ValidUtcTicks ts₁ (BlindIso8601.utcTicksInt ts₁).toNat :=
        ⟨Int.toNat_of_nonneg hr₁.1, by
          have h1 := Int.toNat_of_nonneg hr₁.1
          have h2 := hr₁.2
          simp only [Int.ofNat_eq_natCast] at h1 h2
          omega⟩
      have ht₂ : BlindIso8601.ValidUtcTicks ts₂ (BlindIso8601.utcTicksInt ts₂).toNat :=
        ⟨Int.toNat_of_nonneg hr₂.1, by
          have h1 := Int.toNat_of_nonneg hr₂.1
          have h2 := hr₂.2
          simp only [Int.ofNat_eq_natCast] at h1 h2
          omega⟩
      have h1 := (iso8601BackwardWitness_eq_some_iff _ _).mpr ⟨ts₁, hs₁, rfl, ht₁⟩
      have h2 := (iso8601BackwardWitness_eq_some_iff _ _).mpr ⟨ts₂, hs₂, rfl, ht₂⟩
      rw [h1, h2, heq]
    · intro ts₁ ts₂ hs₁ hs₂ hr₁ hr₂ hlt
      have h1eq := Int.toNat_of_nonneg hr₁.1
      have h2eq := Int.toNat_of_nonneg hr₂.1
      have ht₁ : BlindIso8601.ValidUtcTicks ts₁ (BlindIso8601.utcTicksInt ts₁).toNat :=
        ⟨h1eq, by have h2 := hr₁.2; simp only [Int.ofNat_eq_natCast] at h1eq h2; omega⟩
      have ht₂ : BlindIso8601.ValidUtcTicks ts₂ (BlindIso8601.utcTicksInt ts₂).toNat :=
        ⟨h2eq, by have h2 := hr₂.2; simp only [Int.ofNat_eq_natCast] at h2eq h2; omega⟩
      refine ⟨(BlindIso8601.utcTicksInt ts₁).toNat, (BlindIso8601.utcTicksInt ts₂).toNat,
        (iso8601BackwardWitness_eq_some_iff _ _).mpr ⟨ts₁, hs₁, rfl, ht₁⟩,
        (iso8601BackwardWitness_eq_some_iff _ _).mpr ⟨ts₂, hs₂, rfl, ht₂⟩, ?_⟩
      omega
    · intro ts hs hr hms
      have heq := Int.toNat_of_nonneg hr.1
      have ht : BlindIso8601.ValidUtcTicks ts (BlindIso8601.utcTicksInt ts).toNat :=
        ⟨heq, by have h2 := hr.2; simp only [Int.ofNat_eq_natCast] at heq h2; omega⟩
      exact ⟨(BlindIso8601.utcTicksInt ts).toNat,
        (iso8601BackwardWitness_eq_some_iff _ _).mpr ⟨ts, hs, rfl, ht⟩,
        blindIso_ms_div ts hms ht⟩
  · have hspec := hmine.2
      ⟨"parses exact 7-digit 100ns UTC ticks iff input is a valid in-range ISO-8601 timestamp"
        , fun f => ∀ s, Iso8601Spec s (f s)⟩
      (by simp [iso8601Record])
    have hsome : iso8601BackwardWitness "2026-01-01t00:00:00Z" = some lowerTInstant.utcTicks :=
      (hspec "2026-01-01t00:00:00Z" lowerTInstant.utcTicks).mpr ⟨lowerTInstant, lowerTInstant_format, rfl⟩
    have hvalid := (iso8601BackwardWitness_eq_some_iff _ _).mp hsome
    obtain ⟨ts, hs, hfmt, ht⟩ := hvalid
    exact lowerT_not_blindIso ⟨ts, lowerTInstant.utcTicks, hs, hfmt, ht⟩

private theorem ne_nil_len_pos {α : Type} {l : List α} (h : l ≠ []) : 0 < l.length := by
  cases l with
  | nil => exact absurd rfl h
  | cons _ _ => simp

private theorem joinSlash_len_pos {segs : List (List Char)} (hne : segs ≠ [])
    (hall : ∀ s ∈ segs, HealthyPathSeg s) : 0 < (joinSlash segs).length := by
  cases segs with
  | nil => exact absurd rfl hne
  | cons seg rest =>
    have h1 := ne_nil_len_pos (hall seg List.mem_cons_self).1
    cases rest with
    | nil => simpa [joinSlash] using h1
    | cons _ _ =>
      simp only [joinSlash, List.length_append, List.length_cons]
      omega

theorem slash_not_healthyCliPath : ¬ HealthyCliPath true "/" := by
  rintro ⟨isAbs, hasTrail, segs, _, hne, hall, hEq, _, _⟩
  have hList := congrArg String.toList hEq
  simp only [String.toList_ofList] at hList
  have hlen := congrArg List.length hList
  have hj := joinSlash_len_pos hne hall
  cases isAbs <;> cases hasTrail
  · cases segs with
    | nil => exact hne rfl
    | cons seg rest =>
      cases rest with
      | nil =>
        simp only [Bool.false_eq_true, ↓reduceIte, List.nil_append, List.append_nil, joinSlash] at hList
        have hmem : '/' ∈ seg := by rw [← hList]; exact List.mem_cons_self
        exact ((hall seg List.mem_cons_self).2.2.2 '/' hmem).1 rfl
      | cons seg2 rest2 =>
        simp only [Bool.false_eq_true, ↓reduceIte, List.nil_append, List.append_nil, joinSlash,
          List.length_append, List.length_cons] at hlen
        have h1 := ne_nil_len_pos (hall seg List.mem_cons_self).1
        have h2 := joinSlash_len_pos (segs := seg2 :: rest2) (by simp)
          (fun s hs => hall s (List.mem_cons_of_mem seg hs))
        change 1 = _ at hlen
        omega
  · simp only [Bool.false_eq_true, ↓reduceIte, List.nil_append, List.length_append,
      List.length_cons, List.length_nil] at hlen
    change 1 = _ at hlen
    omega
  · simp only [Bool.false_eq_true, ↓reduceIte, List.append_nil, List.length_append,
      List.length_cons, List.length_nil] at hlen
    change 1 = _ at hlen
    omega
  · simp only [↓reduceIte, List.length_append, List.length_cons, List.length_nil] at hlen
    change 1 = _ at hlen
    omega

private theorem slash_valid_blindCliPath : BlindCliPath.validCliPath true "/" := by
  refine ⟨by decide, ?_, ?_, ?_, ?_, ?_, fun h => nomatch h⟩
  · unfold BlindCliPath.hasTraversalSegment
    change ¬ (['.'] ∈ [[], []] ∨ ['.', '.'] ∈ [[], []])
    decide
  · unfold BlindCliPath.hasDoubleSlash
    change ¬ (('/' = '/' ∧ ([] : List Char).head? = some '/') ∨ False)
    decide
  · unfold BlindCliPath.hasBackslash
    decide
  · rintro ⟨c, hc, hctrl⟩
    have : c = '/' := List.mem_singleton.mp hc
    subst this
    unfold BlindCliPath.isAsciiControl at hctrl
    rcases hctrl with h | h <;> exact absurd h (by decide)
  · rintro (⟨c, hc, hw⟩ | ⟨c, hc, hw⟩)
    · have : c = '/' := Option.some.inj hc.symm
      subst this
      unfold BlindCliPath.isAsciiWhitespace at hw
      rcases hw with h | h <;> exact absurd h (by decide)
    · have : c = '/' := Option.some.inj hc.symm
      subst this
      unfold BlindCliPath.isAsciiWhitespace at hw
      rcases hw with h | h <;> exact absurd h (by decide)

noncomputable def cliPathForwardWitness (b : Bool) (s : String) : Bool := by
  classical
  exact if HealthyCliPath b s then true else false

theorem cliPath_forward_separates :
    cliPathRecord.Meets cliPathForwardWitness ∧
    ¬ BlindCliPath.blindCliPathRecord.Meets cliPathForwardWitness := by
  refine ⟨⟨(fun _ h => nomatch h), fun p hp => ?_⟩, fun hblind => ?_⟩
  · rcases List.mem_cons.mp hp with rfl | hp
    · intro b s
      unfold cliPathForwardWitness CliPathSpec
      simp
    · exact nomatch hp
  · have hacc := hblind.2
      { name := "acceptsValid"
        holds := fun w => ∀ allowTrailing s, BlindCliPath.validCliPath allowTrailing s → w allowTrailing s = true }
      (by simp [BlindCliPath.blindCliPathRecord])
    have ht : cliPathForwardWitness true "/" = true := hacc true "/" slash_valid_blindCliPath
    unfold cliPathForwardWitness at ht
    simp only [ite_eq_left_iff, Bool.false_eq_true, imp_false, Classical.not_not] at ht
    exact slash_not_healthyCliPath ht

noncomputable def cliPathBackwardWitness (b : Bool) (s : String) : Bool := by
  classical
  exact if BlindCliPath.validCliPath b s then true else false

theorem cliPath_backward_separates :
    BlindCliPath.blindCliPathRecord.Meets cliPathBackwardWitness ∧
    ¬ cliPathRecord.Meets cliPathBackwardWitness := by
  refine ⟨⟨(fun _ h => nomatch h), fun p hp => ?_⟩, fun hmine => ?_⟩
  · simp only [BlindCliPath.blindCliPathRecord, List.mem_cons, List.not_mem_nil, or_false] at hp
    rcases hp with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
    · intro b; unfold cliPathBackwardWitness; simp [BlindCliPath.validCliPath]
    · intro b s h; unfold cliPathBackwardWitness; simp [BlindCliPath.validCliPath, h]
    · intro b s h; unfold cliPathBackwardWitness; simp [BlindCliPath.validCliPath, h]
    · intro b s h; unfold cliPathBackwardWitness; simp [BlindCliPath.validCliPath, h]
    · intro b s h; unfold cliPathBackwardWitness; simp [BlindCliPath.validCliPath, h]
    · intro b s h; unfold cliPathBackwardWitness; simp [BlindCliPath.validCliPath, h]
    · intro s h; unfold cliPathBackwardWitness; simp [BlindCliPath.validCliPath, h]
    · intro b s h; unfold cliPathBackwardWitness; simp [h]
  · have hspec := hmine.2
      ⟨"accepts a CLI or environment path iff it is canonical with no traversal, control chars, or backslashes"
        , fun f => ∀ allowTrailing s, CliPathSpec allowTrailing s (f allowTrailing s)⟩
      (by simp [cliPathRecord])
    have ht : cliPathBackwardWitness true "/" = true := by
      unfold cliPathBackwardWitness
      simp [slash_valid_blindCliPath]
    exact slash_not_healthyCliPath ((hspec true "/").mp ht)

private theorem safeTlaChar_iff_blind (c : Char) :
    isSafeTlaChar c = true ↔ BlindTlaIdent.isSafeTlaIdentChar c := by
  simp [isSafeTlaChar, BlindTlaIdent.isSafeTlaIdentChar, or_assoc]

private theorem healthyTlaIdent_iff_blind (b : Bool) (s : String) :
    HealthyTlaIdent b s ↔ BlindTlaIdent.validTlaIdent b s := by
  unfold HealthyTlaIdent BlindTlaIdent.validTlaIdent BlindTlaIdent.withinMaxTlaIdentLen
    BlindTlaIdent.allSafeTlaIdentChars BlindTlaIdent.maxTlaIdentLen
  constructor
  · rintro ⟨h1, h2, h3⟩
    refine ⟨fun hemp => ?_, h2, fun c hc => (safeTlaChar_iff_blind c).mp (h3 c hc)⟩
    rcases h1 with hb | hne
    · exact hb
    · subst hemp; exact absurd rfl hne
  · rintro ⟨h1, h2, h3⟩
    refine ⟨?_, h2, fun c hc => (safeTlaChar_iff_blind c).mpr (h3 c hc)⟩
    by_cases hs : s.toList = []
    · left
      exact h1 (by have := congrArg String.ofList hs; simpa [String.ofList_toList] using this)
    · right; exact hs

theorem tlaIdent_implies_blind (w : Bool → String → Bool)
    (h : tlaIdentRecord.Meets w) : BlindTlaIdent.blindTlaIdentRecord.Meets w := by
  have hspec : ∀ b s, w b s = true ↔ HealthyTlaIdent b s := h.2 _ List.mem_cons_self
  refine ⟨(fun _ hx => nomatch hx), fun p hp => ?_⟩
  simp only [BlindTlaIdent.blindTlaIdentRecord, List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl | rfl | rfl | rfl
  · intro b
    cases b
    · exact Bool.eq_false_iff.mpr fun ht => sampleIdent_empty_bad ((hspec false "").mp ht)
    · exact (hspec true "").mpr sampleIdent_empty_ok
  · intro s hne
    have hneL : s.toList ≠ [] := fun hemp =>
      hne (by have := congrArg String.ofList hemp; simpa [String.ofList_toList] using this)
    apply Bool.eq_iff_iff.mpr
    rw [hspec true s, hspec false s]
    unfold HealthyTlaIdent
    constructor
    · rintro ⟨_, h2, h3⟩; exact ⟨Or.inr hneL, h2, h3⟩
    · rintro ⟨_, h2, h3⟩; exact ⟨Or.inl rfl, h2, h3⟩
  · intro b s ht
    exact ((healthyTlaIdent_iff_blind b s).mp ((hspec b s).mp ht)).2.1
  · intro b s ht
    exact ((healthyTlaIdent_iff_blind b s).mp ((hspec b s).mp ht)).2.2
  · intro b s ht c hc hhaz
    have hsafe := tlaIdent_no_injection ((hspec b s).mp ht) c hc
    unfold BlindTlaIdent.isTlaStringHazard at hhaz
    rcases hhaz with hq | hbs | hlf | hcr | hlt | hdel
    · exact hsafe.1 hq
    · exact hsafe.2.1 hbs
    · exact hsafe.2.2.1 hlf
    · exact hsafe.2.2.2.1 hcr
    · have hc0 := hsafe.2.2.2.2
      simp only [Healthy.isAsciiControl, Bool.or_eq_false_iff, decide_eq_false_iff_not] at hc0
      exact hc0.1 hlt
    · have hc0 := hsafe.2.2.2.2
      simp only [Healthy.isAsciiControl, Bool.or_eq_false_iff, beq_eq_false_iff_ne] at hc0
      exact hc0.2 hdel
  · intro b s hv
    exact (hspec b s).mpr ((healthyTlaIdent_iff_blind b s).mpr hv)

theorem blind_implies_tlaIdent (w : Bool → String → Bool)
    (h : BlindTlaIdent.blindTlaIdentRecord.Meets w) : tlaIdentRecord.Meets w := by
  have h1 : ∀ b, w b "" = b := h.2 _ List.mem_cons_self
  have h3 : ∀ b s, w b s = true → BlindTlaIdent.withinMaxTlaIdentLen s :=
    h.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self))
  have h4 : ∀ b s, w b s = true → BlindTlaIdent.allSafeTlaIdentChars s :=
    h.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self)))
  have h6 : ∀ b s, BlindTlaIdent.validTlaIdent b s → w b s = true :=
    h.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _
      (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self)))))
  refine ⟨(fun _ hx => nomatch hx), fun p hp => ?_⟩
  rcases List.mem_cons.mp hp with rfl | hp
  · intro b s
    unfold TlaIdentSpec
    rw [healthyTlaIdent_iff_blind]
    constructor
    · intro ht
      refine ⟨fun hemp => ?_, h3 b s ht, h4 b s ht⟩
      rw [hemp, h1 b] at ht
      exact ht
    · exact h6 b s
  · exact nomatch hp

private theorem pairwise_iff_getElem_lt {α : Type} [LT α] {xs : List α} :
    xs.Pairwise (· < ·) ↔
      ∀ (i j : Nat) (hi : i < xs.length) (hj : j < xs.length), i < j → xs[i]'hi < xs[j]'hj := by
  rw [List.pairwise_iff_getElem]

private theorem map_snd_eq_range'_iff {α : Type} (ps : List (α × Nat)) :
    ps.map Prod.snd = List.range' 1 ps.length ↔
      ∀ (i : Nat) (h : i < ps.length), (ps[i]'h).2 = i + 1 := by
  constructor
  · intro heq i hi
    have hget := congrArg (fun l => l[i]?) heq
    have h1 : (ps.map Prod.snd)[i]? = some (ps[i]'hi).2 := by simp [hi]
    have h2 : (List.range' 1 ps.length)[i]? = some (1 + i) := by
      rw [List.getElem?_range' (by omega)]
      simp
    rw [h1, h2] at hget
    have := Option.some.inj hget
    omega
  · intro hall
    apply List.ext_getElem
    · simp
    · intro i hi1 hi2
      simp only [List.getElem_map, List.getElem_range']
      have hi : i < ps.length := by simpa using hi1
      have := hall i hi
      omega

theorem ordinalCompress_implies_blind (w : List String → List (String × Nat))
    (h : ordinalCompressRecord.Meets w) : BlindOrdinalCompress.blindOrdinalCompressRecord.Meets w := by
  have h1 : ∀ xs, KeysSortedStr (w xs) := h.2 _ List.mem_cons_self
  have h2 : ∀ xs, ExactKeysStr xs (w xs) := h.2 _ (List.mem_cons_of_mem _ List.mem_cons_self)
  have h3 : ∀ xs, ContiguousIdsStr (w xs) :=
    h.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self))
  refine ⟨(fun _ hx => nomatch hx), fun p hp => ?_⟩
  simp only [BlindOrdinalCompress.blindOrdinalCompressRecord, List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl | rfl | rfl | rfl
  · intro xs s hs
    have hmem := (h2 xs s).mp hs
    obtain ⟨⟨k, n⟩, hkn, hk⟩ := List.mem_map.mp hmem
    simp only at hk
    subst hk
    exact ⟨n, hkn⟩
  · intro xs s ⟨n, hmem⟩
    exact (h2 xs s).mpr (List.mem_map.mpr ⟨(s, n), hmem, rfl⟩)
  · intro xs i j hi hj hij
    have hp' := pairwise_iff_getElem_lt.mp (h1 xs)
    have := hp' i j (by simpa using hi) (by simpa using hj) hij
    simpa using this
  · intro xs i hi
    exact (map_snd_eq_range'_iff (w xs)).mp (h3 xs) i hi
  · intro xs p q hpq hqq
    exact (ordinalCompress_order_preserving ⟨h1 xs, h2 xs, h3 xs⟩ hpq hqq).symm
  · intro xs ys hsame
    have hspecX : OrdinalCompressSpec xs (w xs) := ⟨h1 xs, h2 xs, h3 xs⟩
    have hspecY : OrdinalCompressSpec xs (w ys) :=
      ⟨h1 ys, fun x => (hsame x).trans (h2 ys x), h3 ys⟩
    exact ordinalCompressSpec_unique hspecX hspecY

theorem blind_implies_ordinalCompress (w : List String → List (String × Nat))
    (h : BlindOrdinalCompress.blindOrdinalCompressRecord.Meets w) : ordinalCompressRecord.Meets w := by
  have h1 : ∀ xs s, s ∈ xs → BlindOrdinalCompress.HasKey s (w xs) :=
    h.2 _ List.mem_cons_self
  have h2 : ∀ xs s, BlindOrdinalCompress.HasKey s (w xs) → s ∈ xs :=
    h.2 _ (List.mem_cons_of_mem _ List.mem_cons_self)
  have h3 : ∀ xs, BlindOrdinalCompress.KeysStrictlyAscending (w xs) :=
    h.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self))
  have h4 : ∀ xs, BlindOrdinalCompress.ContiguousOrdinals (w xs) :=
    h.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self)))
  refine ⟨(fun _ hx => nomatch hx), fun p hp => ?_⟩
  simp only [ordinalCompressRecord, List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl
  · intro xs
    apply pairwise_iff_getElem_lt.mpr
    intro i j hi hj hij
    have hi' : i < (w xs).length := by simpa using hi
    have hj' : j < (w xs).length := by simpa using hj
    simpa using h3 xs i j hi' hj' hij
  · intro xs x
    constructor
    · intro hx
      obtain ⟨n, hn⟩ := h1 xs x hx
      exact List.mem_map.mpr ⟨(x, n), hn, rfl⟩
    · intro hx
      obtain ⟨⟨k, n⟩, hkn, hk⟩ := List.mem_map.mp hx
      simp only at hk
      subst hk
      exact h2 xs k ⟨n, hkn⟩
  · intro xs
    exact (map_snd_eq_range'_iff (w xs)).mpr (h4 xs)

private theorem range'_1_eq_map_range (n : Nat) :
    List.range' 1 n = (List.range n).map (fun k => k + 1) := by
  apply List.ext_getElem
  · simp
  · intro i hi1 hi2
    simp only [List.getElem_range', List.getElem_map, List.getElem_range]
    omega

theorem tickCompress_implies_blind (w : List Nat → List (Nat × Nat))
    (h : tickCompressRecord.Meets w) : BlindTickCompress.blindTickCompressRecord.Meets w := by
  have h1 : ∀ xs, KeysSortedNat (w xs) := h.2 _ List.mem_cons_self
  have h2 : ∀ xs, ExactKeysNat xs (w xs) := h.2 _ (List.mem_cons_of_mem _ List.mem_cons_self)
  have h3 : ∀ xs, ContiguousIdsNat (w xs) :=
    h.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self))
  refine ⟨(fun _ hx => nomatch hx), fun p hp => ?_⟩
  simp only [BlindTickCompress.blindTickCompressRecord, List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl | rfl | rfl | rfl
  · intro xs t ht
    obtain ⟨⟨k, n⟩, hkn, hk⟩ := List.mem_map.mp ((h2 xs t).mp ht)
    simp only at hk
    subst hk
    exact ⟨n, hkn⟩
  · intro xs t o hmem
    exact (h2 xs t).mpr (List.mem_map.mpr ⟨(t, o), hmem, rfl⟩)
  · exact h1
  · intro xs
    unfold BlindTickCompress.ContiguousOneBased
    have := h3 xs
    unfold ContiguousIdsNat at this
    rw [this, List.length_range', range'_1_eq_map_range]
  · intro xs t1 o1 t2 o2 hm1 hm2
    exact (tickCompress_order_preserving ⟨h1 xs, h2 xs, h3 xs⟩ hm1 hm2).symm
  · intro xs ys hsame
    have hspecX : TickCompressSpec xs (w xs) := ⟨h1 xs, h2 xs, h3 xs⟩
    have hspecY : TickCompressSpec xs (w ys) :=
      ⟨h1 ys, fun x => (hsame x).trans (h2 ys x), h3 ys⟩
    exact tickCompressSpec_unique hspecX hspecY

theorem blind_implies_tickCompress (w : List Nat → List (Nat × Nat))
    (h : BlindTickCompress.blindTickCompressRecord.Meets w) : tickCompressRecord.Meets w := by
  have h1 : ∀ xs t, t ∈ xs → ∃ ord, (t, ord) ∈ w xs :=
    h.2 _ List.mem_cons_self
  have h2 : ∀ xs t ord, (t, ord) ∈ w xs → t ∈ xs :=
    h.2 _ (List.mem_cons_of_mem _ List.mem_cons_self)
  have h3 : ∀ xs, BlindTickCompress.StrictlyAscending ((w xs).map Prod.fst) :=
    h.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self))
  have h4 : ∀ xs, BlindTickCompress.ContiguousOneBased ((w xs).map Prod.snd) :=
    h.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self)))
  refine ⟨(fun _ hx => nomatch hx), fun p hp => ?_⟩
  simp only [tickCompressRecord, List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl
  · exact h3
  · intro xs x
    constructor
    · intro hx
      obtain ⟨o, ho⟩ := h1 xs x hx
      exact List.mem_map.mpr ⟨(x, o), ho, rfl⟩
    · intro hx
      obtain ⟨⟨k, o⟩, hko, hk⟩ := List.mem_map.mp hx
      simp only at hk
      subst hk
      exact h2 xs k o hko
  · intro xs
    unfold ContiguousIdsNat
    have hcont := h4 xs
    unfold BlindTickCompress.ContiguousOneBased at hcont
    rw [List.length_map, ← range'_1_eq_map_range] at hcont
    exact hcont

private theorem reverse_find?_eq_some_iff {α : Type} (p : α → Bool) :
    (l : List α) → {x : α} →
    l.reverse.find? p = some x ↔
      ∃ pre post, l = pre ++ (x :: post) ∧ p x = true ∧ ∀ e ∈ post, p e = false := by
  intro l x
  have haux : ∀ (r : List α),
      r.find? p = some x ↔ ∃ a b, r = a ++ (x :: b) ∧ p x = true ∧ ∀ e ∈ a, p e = false := by
    intro r
    induction r with
    | nil =>
      constructor
      · intro h; simp at h
      · rintro ⟨a, b, h, _, _⟩
        cases a <;> simp at h
    | cons hd tl ih =>
      simp only [List.find?_cons]
      cases hhd : p hd with
      | true =>
        constructor
        · intro heq
          have hx := Option.some.inj heq
          subst hx
          exact ⟨[], tl, rfl, hhd, fun _ h => nomatch h⟩
        · rintro ⟨a, b, heq, hpx, hfa⟩
          cases a with
          | nil =>
            simp only [List.nil_append, List.cons.injEq] at heq
            rw [heq.1]
          | cons a0 as =>
            simp only [List.cons_append, List.cons.injEq] at heq
            have hfalse := hfa a0 List.mem_cons_self
            rw [← heq.1, hhd] at hfalse
            cases hfalse
      | false =>
        rw [ih]
        constructor
        · rintro ⟨a, b, heq, hpx, hfa⟩
          refine ⟨hd :: a, b, by rw [heq]; rfl, hpx, fun e he => ?_⟩
          rcases List.mem_cons.mp he with rfl | he'
          · exact hhd
          · exact hfa e he'
        · rintro ⟨a, b, heq, hpx, hfa⟩
          cases a with
          | nil =>
            simp only [List.nil_append, List.cons.injEq] at heq
            rw [← heq.1, hhd] at hpx
            cases hpx
          | cons a0 as =>
            simp only [List.cons_append, List.cons.injEq] at heq
            exact ⟨as, b, heq.2, hpx, fun e he => hfa e (List.mem_cons_of_mem a0 he)⟩
  rw [haux l.reverse]
  constructor
  · rintro ⟨a, b, heq, hpx, hfa⟩
    refine ⟨b.reverse, a.reverse, ?_, hpx, fun e he => hfa e (List.mem_reverse.mp he)⟩
    have hrev := congrArg List.reverse heq
    simp only [List.reverse_reverse, List.reverse_append, List.reverse_cons, List.append_assoc] at hrev
    simpa [List.cons_append] using hrev
  · rintro ⟨pre, post, heq, hpx, hfp⟩
    refine ⟨post.reverse, pre.reverse, ?_, hpx, fun e he => hfp e (List.mem_reverse.mp he)⟩
    have hrev := congrArg List.reverse heq
    simp only [List.reverse_append, List.reverse_cons, List.append_assoc] at hrev
    simpa [List.cons_append] using hrev

private theorem reverse_find?_eq_none_iff {α : Type} (p : α → Bool) (l : List α) :
    l.reverse.find? p = none ↔ ∀ e ∈ l, p e = false := by
  rw [List.find?_eq_none]
  constructor
  · intro h e he
    exact Bool.eq_false_iff.mpr (h e (List.mem_reverse.mpr he))
  · intro h e he ht
    have hf := h e (List.mem_reverse.mp he)
    rw [ht] at hf
    cases hf

private theorem exactHistoryMatch_iff_blind (val ticks : Nat) (del : Bool) (e : Nat × Nat × Bool × Nat) :
    exactHistoryMatch val ticks del e = true ↔ BlindAssumedVersion.exactMatch val ticks del e := by
  rcases e with ⟨v, t, d, ver⟩
  simp [exactHistoryMatch, BlindAssumedVersion.exactMatch, and_assoc]

private theorem msHistoryMatch_iff_blind (val ticks : Nat) (del : Bool) (e : Nat × Nat × Bool × Nat) :
    msHistoryMatch val ticks del e = true ↔ BlindAssumedVersion.msMatch val ticks del e := by
  rcases e with ⟨v, t, d, ver⟩
  simp [msHistoryMatch, BlindAssumedVersion.msMatch, BlindAssumedVersion.ticksPerMs, and_assoc]

theorem assumedVersion_implies_blind
    (w : List (Nat × Nat × Bool × Nat) → Nat → Nat → Bool → Nat → Nat)
    (h : assumedVersionRecord.Meets w) : BlindAssumedVersion.blindAssumedVersionRecord.Meets w := by
  have hspec : ∀ hist v t d m, AssumedVersionSpec hist v t d m (w hist v t d m) :=
    h.2 _ List.mem_cons_self
  refine ⟨(fun _ hx => nomatch hx), fun p hp => ?_⟩
  simp only [BlindAssumedVersion.blindAssumedVersionRecord, List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl | rfl
  · intro hist val ticks del m ver ⟨pre, post, v, t, d, hEq, hmatch, hnone⟩
    have hfind : hist.reverse.find? (exactHistoryMatch val ticks del) = some (val, ticks, del, ver) := by
      rcases hmatch with ⟨rfl, rfl, rfl⟩
      exact (reverse_find?_eq_some_iff _ hist).mpr ⟨pre, post, hEq,
        (exactHistoryMatch_iff_blind _ _ _ _).mpr ⟨rfl, rfl, rfl⟩,
        fun e he => Bool.eq_false_iff.mpr fun ht => hnone e he ((exactHistoryMatch_iff_blind _ _ _ _).mp ht)⟩
    exact assumedVersion_exact_priority hfind (hspec hist val ticks del m)
  · intro hist val ticks del m ver hnoExact hms ⟨pre, post, v, t, d, hEq, hmatch, hnone⟩
    have hfindNone : hist.reverse.find? (exactHistoryMatch val ticks del) = none :=
      (reverse_find?_eq_none_iff _ hist).mpr fun e he =>
        Bool.eq_false_iff.mpr fun ht => hnoExact e he ((exactHistoryMatch_iff_blind _ _ _ _).mp ht)
    have hfindMs : hist.reverse.find? (msHistoryMatch val ticks del) = some (v, t, d, ver) :=
      (reverse_find?_eq_some_iff _ hist).mpr ⟨pre, post, hEq,
        (msHistoryMatch_iff_blind _ _ _ _).mpr hmatch,
        fun e he => Bool.eq_false_iff.mpr fun ht => hnone e he ((msHistoryMatch_iff_blind _ _ _ _).mp ht)⟩
    have hs := hspec hist val ticks del m
    unfold AssumedVersionSpec at hs
    have hmod : ticks % 10000 = 0 := hms
    rw [hfindNone] at hs
    simp only [hmod, ↓reduceIte, hfindMs] at hs
    exact hs
  · intro hist val ticks del m hnoExact hnotMs
    have hfindNone : hist.reverse.find? (exactHistoryMatch val ticks del) = none :=
      (reverse_find?_eq_none_iff _ hist).mpr fun e he =>
        Bool.eq_false_iff.mpr fun ht => hnoExact e he ((exactHistoryMatch_iff_blind _ _ _ _).mp ht)
    exact assumedVersion_no_subms_fallback hfindNone hnotMs (hspec hist val ticks del m)
  · intro hist val ticks del m hnoExact hnoMs
    have hfindNone : hist.reverse.find? (exactHistoryMatch val ticks del) = none :=
      (reverse_find?_eq_none_iff _ hist).mpr fun e he =>
        Bool.eq_false_iff.mpr fun ht => hnoExact e he ((exactHistoryMatch_iff_blind _ _ _ _).mp ht)
    have hfindMsNone : hist.reverse.find? (msHistoryMatch val ticks del) = none :=
      (reverse_find?_eq_none_iff _ hist).mpr fun e he =>
        Bool.eq_false_iff.mpr fun ht => hnoMs e he ((msHistoryMatch_iff_blind _ _ _ _).mp ht)
    have hs := hspec hist val ticks del m
    unfold AssumedVersionSpec at hs
    rw [hfindNone] at hs
    by_cases hmod : ticks % 10000 = 0
    · simp only [hmod, ↓reduceIte, hfindMsNone] at hs
      exact hs
    · simp only [hmod, ↓reduceIte] at hs
      exact hs

theorem blind_implies_assumedVersion
    (w : List (Nat × Nat × Bool × Nat) → Nat → Nat → Bool → Nat → Nat)
    (h : BlindAssumedVersion.blindAssumedVersionRecord.Meets w) : assumedVersionRecord.Meets w := by
  have h1 := h.2 _ List.mem_cons_self
  have h2 := h.2 _ (List.mem_cons_of_mem _ List.mem_cons_self)
  have h3 := h.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self))
  have h4 := h.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self)))
  refine ⟨(fun _ hx => nomatch hx), fun p hp => ?_⟩
  rcases List.mem_cons.mp hp with rfl | hp
  · intro hist val ticks del m
    unfold AssumedVersionSpec
    cases hf : hist.reverse.find? (exactHistoryMatch val ticks del) with
    | some e =>
      rcases e with ⟨v, t, d, ver⟩
      obtain ⟨pre, post, hEq, hpt, hpf⟩ := (reverse_find?_eq_some_iff _ hist).mp hf
      exact h1 hist val ticks del m ver ⟨pre, post, v, t, d, hEq,
        (exactHistoryMatch_iff_blind _ _ _ _).mp hpt,
        fun e' he' hmt => Bool.false_ne_true ((hpf e' he').symm.trans ((exactHistoryMatch_iff_blind _ _ _ _).mpr hmt))⟩
    | none =>
      have hnoExact : ∀ e ∈ hist, ¬ BlindAssumedVersion.exactMatch val ticks del e := by
        intro e he hm
        have hf' := (reverse_find?_eq_none_iff _ hist).mp hf e he
        exact Bool.false_ne_true (hf'.symm.trans ((exactHistoryMatch_iff_blind _ _ _ _).mpr hm))
      by_cases hmod : ticks % 10000 = 0
      · simp only [hmod, ↓reduceIte]
        cases hms : hist.reverse.find? (msHistoryMatch val ticks del) with
        | some e =>
          rcases e with ⟨v, t, d, ver⟩
          obtain ⟨pre, post, hEq, hpt, hpf⟩ := (reverse_find?_eq_some_iff _ hist).mp hms
          exact h2 hist val ticks del m ver hnoExact hmod ⟨pre, post, v, t, d, hEq,
            (msHistoryMatch_iff_blind _ _ _ _).mp hpt,
            fun e' he' hmt => Bool.false_ne_true ((hpf e' he').symm.trans ((msHistoryMatch_iff_blind _ _ _ _).mpr hmt))⟩
        | none =>
          have hnoMs : ∀ e ∈ hist, ¬ BlindAssumedVersion.msMatch val ticks del e := by
            intro e he hm
            have hf' := (reverse_find?_eq_none_iff _ hist).mp hms e he
            exact Bool.false_ne_true (hf'.symm.trans ((msHistoryMatch_iff_blind _ _ _ _).mpr hm))
          exact h4 hist val ticks del m hnoExact hnoMs
      · simp only [hmod, ↓reduceIte]
        exact h3 hist val ticks del m hnoExact hmod
  · exact nomatch hp

private theorem isPrefixOf_eq_true_iff_append {α : Type} [BEq α] [LawfulBEq α] :
    (needle hay : List α) → needle.isPrefixOf hay = true ↔ ∃ suf, hay = needle ++ suf
  | [], hay => ⟨fun _ => ⟨hay, rfl⟩, fun _ => rfl⟩
  | _ :: _, [] => ⟨(fun h => nomatch h), fun ⟨_, h⟩ => nomatch h⟩
  | a :: as, b :: bs => by
    simp only [List.isPrefixOf_cons_cons, Bool.and_eq_true, beq_iff_eq, isPrefixOf_eq_true_iff_append as bs]
    constructor
    · rintro ⟨rfl, suf, rfl⟩
      exact ⟨suf, rfl⟩
    · rintro ⟨suf, heq⟩
      have ⟨h1, h2⟩ := List.cons.inj heq
      exact ⟨h1.symm, suf, h2⟩

private theorem listContainsSub_iff_append (needle hay : List Char) :
    listContainsSub needle hay = true ↔ ∃ pre suf, hay = pre ++ needle ++ suf := by
  induction hay with
  | nil =>
    cases needle with
    | nil =>
      exact ⟨fun _ => ⟨[], [], rfl⟩, fun _ => rfl⟩
    | cons _ _ =>
      refine ⟨(fun h => nomatch h), ?_⟩
      rintro ⟨pre, suf, heq⟩
      cases pre <;> simp at heq
  | cons c cs ih =>
    cases needle with
    | nil =>
      exact ⟨fun _ => ⟨[], c :: cs, rfl⟩, fun _ => rfl⟩
    | cons n ns =>
      simp only [listContainsSub, Bool.or_eq_true, isPrefixOf_eq_true_iff_append, ih]
      constructor
      · rintro (⟨suf, heq⟩ | ⟨pre, suf, heq⟩)
        · exact ⟨[], suf, heq⟩
        · exact ⟨c :: pre, suf, by rw [heq]; rfl⟩
      · rintro ⟨pre, suf, heq⟩
        cases pre with
        | nil => exact Or.inl ⟨suf, by simpa using heq⟩
        | cons p ps =>
          simp only [List.cons_append, List.cons.injEq] at heq
          exact Or.inr ⟨ps, suf, heq.2⟩

private theorem hasSubstr_iff_blind (needle hay : String) :
    HasSubstr needle hay ↔ BlindTlcOutcome.containsSubstr hay needle := by
  unfold HasSubstr BlindTlcOutcome.containsSubstr
  rw [listContainsSub_iff_append]
  constructor
  · rintro ⟨pre, suf, heq⟩
    refine ⟨String.ofList pre, String.ofList suf, ?_⟩
    have h1 : hay = String.ofList hay.toList := (String.ofList_toList).symm
    rw [h1, heq]
    simp only [String.ofList_append, String.ofList_toList]
  · rintro ⟨pre, suf, heq⟩
    refine ⟨pre.toList, suf.toList, ?_⟩
    rw [heq]
    simp only [String.toList_append]

private theorem expectedInvariants_eq_blind :
    expectedInvariants = BlindTlcOutcome.protocolInvariants := rfl

private theorem healthyTlcOutcome_some_other {tag : String}
    (hd : tag ≠ "Deadlock") (ht : tag ≠ "TraceReachedEnd") (code : Int) (out : String) :
    HealthyTlcOutcome (some tag) code out ↔
      tag ∈ expectedInvariants ∧ code = 12 ∧ HasSubstr ("Error: Invariant " ++ tag ++ " is violated.") out := by
  unfold HealthyTlcOutcome
  split <;> simp_all

theorem tlcOutcome_implies_blind (w : Option String → Int → String → Bool)
    (h : tlcOutcomeRecord.Meets w) : BlindTlcOutcome.blindTlcOutcomeRecord.Meets w := by
  have hspec : ∀ e r o, w e r o = true ↔ HealthyTlcOutcome e r o := h.2 _ List.mem_cons_self
  refine ⟨(fun _ hx => nomatch hx), fun p hp => ?_⟩
  simp only [BlindTlcOutcome.blindTlcOutcomeRecord, List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl | rfl | rfl
  · intro code out
    rw [hspec none code out]
    simp only [HealthyTlcOutcome, BlindTlcOutcome.passSentinel]
    rw [hasSubstr_iff_blind]
  · intro code out
    rw [hspec (some "Deadlock") code out]
    simp only [HealthyTlcOutcome, BlindTlcOutcome.deadlockSentinel]
    rw [hasSubstr_iff_blind]
  · intro code out
    rw [hspec (some "TraceReachedEnd") code out]
    simp only [HealthyTlcOutcome, BlindTlcOutcome.temporalSentinel]
    rw [hasSubstr_iff_blind]
  · intro inv code out hinv
    rw [hspec (some inv) code out]
    have hne1 : inv ≠ "Deadlock" := by
      intro heq; subst heq
      unfold BlindTlcOutcome.isProtocolInvariant BlindTlcOutcome.protocolInvariants at hinv
      exact absurd hinv (by decide)
    have hne2 : inv ≠ "TraceReachedEnd" := by
      intro heq; subst heq
      unfold BlindTlcOutcome.isProtocolInvariant BlindTlcOutcome.protocolInvariants at hinv
      exact absurd hinv (by decide)
    have hinv' : inv ∈ expectedInvariants := hinv
    rw [healthyTlcOutcome_some_other hne1 hne2]
    change (inv ∈ expectedInvariants ∧ code = 12 ∧ HasSubstr (BlindTlcOutcome.invariantSentinel inv) out) ↔ _
    rw [hasSubstr_iff_blind]
    exact ⟨fun ⟨_, h1, h2⟩ => ⟨h1, h2⟩, fun ⟨h1, h2⟩ => ⟨hinv', h1, h2⟩⟩
  · intro tag code out hunk
    apply Bool.eq_false_iff.mpr
    intro ht
    have hh := (hspec (some tag) code out).mp ht
    have hne1 : tag ≠ "Deadlock" := fun heq => hunk (Or.inl heq)
    have hne2 : tag ≠ "TraceReachedEnd" := fun heq => hunk (Or.inr (Or.inl heq))
    have hni : ¬ BlindTlcOutcome.isProtocolInvariant tag := fun hi => hunk (Or.inr (Or.inr hi))
    have hh' := (healthyTlcOutcome_some_other hne1 hne2 code out).mp hh
    exact hni hh'.1

theorem blind_implies_tlcOutcome (w : Option String → Int → String → Bool)
    (h : BlindTlcOutcome.blindTlcOutcomeRecord.Meets w) : tlcOutcomeRecord.Meets w := by
  have hpass := h.2 _ List.mem_cons_self
  have hdead := h.2 _ (List.mem_cons_of_mem _ List.mem_cons_self)
  have htemp := h.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self))
  have hinv := h.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self)))
  have hunk := h.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _
    (List.mem_cons_of_mem _ List.mem_cons_self))))
  refine ⟨(fun _ hx => nomatch hx), fun p hp => ?_⟩
  rcases List.mem_cons.mp hp with rfl | hp
  · intro exp code out
    unfold TlcOutcomeSpec
    cases exp with
    | none =>
      simp only [HealthyTlcOutcome]
      rw [hpass code out, hasSubstr_iff_blind]
      rfl
    | some tag =>
      by_cases hd : tag = "Deadlock"
      · subst hd
        simp only [HealthyTlcOutcome]
        rw [hdead code out, hasSubstr_iff_blind]
        rfl
      · by_cases ht : tag = "TraceReachedEnd"
        · subst ht
          simp only [HealthyTlcOutcome]
          rw [htemp code out, hasSubstr_iff_blind]
          rfl
        · rw [healthyTlcOutcome_some_other hd ht]
          by_cases hi : BlindTlcOutcome.isProtocolInvariant tag
          · rw [hinv tag code out hi, hasSubstr_iff_blind]
            exact ⟨fun ⟨h1, h2⟩ => ⟨hi, h1, h2⟩, fun ⟨_, h1, h2⟩ => ⟨h1, h2⟩⟩
          · have hf := hunk tag code out (fun hk => by
              rcases hk with h1 | h2 | h3
              · exact hd h1
              · exact ht h2
              · exact hi h3)
            rw [hf]
            exact ⟨(fun h => nomatch h), fun ⟨hin, _, _⟩ => absurd hin hi⟩
  · exact nomatch hp

end RxDBVerifySpecification.Comparison
