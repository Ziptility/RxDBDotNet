module

public import LeanIntent.Confirmation

public section

namespace RxDBVerifySpecification.OwnersLog

open LeanIntent

@[expose] def ownersDeclText : String := r#"lean-intent statement 1
kind owners
project rxdb-verify
id owners-1
date 2026-12-15
words 1
| Initial owners declaration for Ziptility/RxDBDotNet rxdb-verify formal specification.
principals 1
principal richard
keys 0
no threshold
"#

@[expose] def iso8601RestatementAnswer : String := r##"lean-intent statement 1
kind answer
project rxdb-verify
id confirm-iso8601-restatement-1
date 2026-12-15
words 1
| proceed per your recommendations. and yes i confirm.
by richard
as owner
record RxDBVerifySpecification.Records.iso8601Record
revision 874
| # The intent record RxDBVerifySpecification.Records.iso8601Record
| 
| Each statement is printed exactly: as Lean syntax that Lean elaborates back to the term its kernel checks, binder names and metadata aside, from the root namespace with nothing opened. The plain words after it are written by a model and are trusted, not proved.
| 
| ## Shape
| 
| ### The subject
| 
| ```lean
| LeanIntent.Shape.function.{0} String (fun (a : String) => Option.{0} Nat)
| ```
| 
| - **Requires:** A pure total function mapping every input String to Option Nat (some UTC ticks or none on rejection).
| - **Rules out:** Partial, effectful, or non-function subjects.
| - **Still allows:** Any total function of type String → Option Nat satisfying the stated property.
| - **Freedom O5 leaves:** Unique function up to extensional equality (O5 .eq).
| 
| ## Domain hypotheses
| 
| None.
| 
| ## Properties
| 
| ### parses exact 7-digit 100ns UTC ticks iff input is a valid in-range ISO-8601 timestamp
| 
| ```lean
| fun (f : String → Option.{0} Nat) => ∀ (s : String), RxDBVerifySpecification.Spec.Iso8601Spec s (f s)
| ```
| 
| - **Requires:** For every input string s and every natural number t, f s equals some t if and only if there exists a valid in-range CalendarInstant whose exact formatted representation is s and whose 100ns UTC ticks since 0001-01-01T00:00:00Z equal t. Valid timestamps use years 0001..9999, valid Gregorian month/day with leap years, 'T' or 't' separator, time 00:00:00..23:59:59, 0 to 7 fractional digits, 'Z'/'z' or signed ±HH:MM offset within ±14:00, and UTC seconds in 0..315537897599.
| - **Rules out:** Always-none refusal, refusing any healthy timestamp, accepting malformed dates, out-of-range offsets (> ±14:00), >7 fractional digits, leap seconds, out-of-range UTC shifts, or truncating sub-millisecond 100ns ticks.
| - **Still allows:** Only the unique total function matching Iso8601Spec at every input string.
| - **Freedom O5 leaves:** None: two functions meeting this record are extensionally equal (O5 .eq).
| 
| ## Vocabulary
| 
| ### Iso8601Spec, a predicate over `Prod.{0, 0} String (Option.{0} Nat)`
| 
| ```lean
| fun (p : Prod.{0, 0} String (Option.{0} Nat)) => RxDBVerifySpecification.Spec.Iso8601Spec (@Prod.fst.{0, 0} String (Option.{0} Nat) p) (@Prod.snd.{0, 0} String (Option.{0} Nat) p)
| ```
| 
| - **Requires:** Iso8601Spec s res holds iff for every Nat t, res = some t iff some valid CalendarInstant formats to s with utcTicks = t.
| - **Rules out:** Returning some t when no valid CalendarInstant formats to s with ticks t, or returning none when one exists.
| - **Still allows:** Exact bidirectional match between s, CalendarInstant.format, and CalendarInstant.utcTicks.
| - **Freedom O5 leaves:** Uniquely determines res for every s (iso8601Spec_unique).
| 
| ## Consequences
| 
| ### accepts_lowercase_t_separator, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : String → Option.{0} Nat) => @Eq.{1} (Option.{0} Nat) (f "2026-01-01t00:00:00Z") (@Option.some.{0} Nat (@OfNat.ofNat.{0} Nat (nat_lit 639028224000000000) (instOfNatNat (nat_lit 639028224000000000))))
| ```
| 
| - **Requires:** Every function meeting iso8601Record parses lowercase 't' date-time separator (RFC 3339 [Tt]) to the same 100ns UTC ticks as uppercase 'T'.
| - **Rules out:** Parsers requiring strict uppercase 'T' only (the Step 3 blind reading).
| - **Still allows:** RFC 3339 case-insensitive 'T'/'t' separator matching the prior trace validator.
| - **Freedom O5 leaves:** Fork for owner decision: keep RFC 3339 [Tt] or restrict to uppercase 'T' only.
| 
| ### healthy_inputs_parse_to_some, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : String → Option.{0} Nat) => ∀ (s : String), RxDBVerifySpecification.Healthy.HealthyIso8601 s → @Exists.{1} Nat (fun (t : Nat) => @Eq.{1} (Option.{0} Nat) (f s) (@Option.some.{0} Nat t))
| ```
| 
| - **Requires:** For every string s satisfying HealthyIso8601, every function meeting the record returns some t.
| - **Rules out:** Refusing any valid in-range ISO-8601 timestamp.
| - **Still allows:** Returning exact UTC ticks for every healthy timestamp.
| - **Freedom O5 leaves:** Exact ticks fixed by Iso8601Spec.
| 
| ### refusal_only_on_unhealthy_input, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : String → Option.{0} Nat) => ∀ (s : String), @Eq.{1} (Option.{0} Nat) (f s) (@Option.none.{0} Nat) → Not (RxDBVerifySpecification.Healthy.HealthyIso8601 s)
| ```
| 
| - **Requires:** For every string s, whenever a function meeting the record returns none, HealthyIso8601 s does not hold.
| - **Rules out:** Extra refusals on valid timestamps or always-refuse subjects.
| - **Still allows:** Refusal strictly on malformed or out-of-range inputs.
| - **Freedom O5 leaves:** Unhealthy inputs always return none.
| 
| ## Definitions the record's meaning reaches
| 
| These are not statements of the record: each is a declaration that a statement above depends on, or that says what it is for a subject to meet the record and for a consequence to hold of it as shown, with everything those depend on in turn. Each is printed in full: its type, a definition's value, or for a definition by structural or well-founded recursion the equation that determines it, and an inductive type's constructors, which for a structure are its fields; a theorem's proof and an opaque constant's value are not, since no term that uses them depends on more than their types. Their plain words are those of the statements that use them.
| 
| ### LeanIntent.Shape
| 
| An inductive type. It has the universe parameter u. Its type:
| 
| ```lean
| Type u → Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 1 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Shape.value
| 
| ```lean
| ∀ (W : Type u), LeanIntent.Shape.{u} W
| ```
| 
| #### LeanIntent.Shape.function
| 
| ```lean
| ∀ (A : Type u), ∀ (B : A → Type u), LeanIntent.Shape.{u} (∀ (x : A), B x)
| ```
| 
| #### LeanIntent.Shape.step
| 
| ```lean
| ∀ (S : Type u), LeanIntent.Shape.{u} (S → S)
| ```
| 
| #### LeanIntent.Shape.stepOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), LeanIntent.Shape.{u} (S → I → S)
| ```
| 
| #### LeanIntent.Shape.action
| 
| ```lean
| ∀ (S : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.actionOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → I → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.bundle
| 
| ```lean
| ∀ {W : Type u}, ∀ {D : Type u}, ∀ (data : W → D), ∀ (first : LeanIntent.Member.{u} W), ∀ (rest : List.{u + 1} (LeanIntent.Member.{u} W)), LeanIntent.Shape.{u} W
| ```
| 
| ### LeanIntent.Member
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Member.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (In : Type u), ∀ (Out : Type u), ∀ (get : W → In → Out), LeanIntent.Member.{u} W
| ```
| 
| ### RxDBVerifySpecification.Spec.Iso8601Spec
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (s : String), ∀ (res : Option.{0} Nat), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (s : String) => fun (res : Option.{0} Nat) => ∀ (t : Nat), Iff (@Eq.{1} (Option.{0} Nat) res (@Option.some.{0} Nat t)) (@Exists.{1} RxDBVerifySpecification.Healthy.CalendarInstant (fun (inst : RxDBVerifySpecification.Healthy.CalendarInstant) => And (@Eq.{1} String (RxDBVerifySpecification.Healthy.CalendarInstant.format inst) s) (@Eq.{1} Nat (RxDBVerifySpecification.Healthy.CalendarInstant.utcTicks inst) t)))
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### RxDBVerifySpecification.Healthy.CalendarInstant.mk
| 
| ```lean
| ∀ (year : Nat), ∀ (month : Nat), ∀ (day : Nat), ∀ (upperT : Bool), ∀ (hour : Nat), ∀ (minute : Nat), ∀ (second : Nat), ∀ (fracDigits : List.{0} Nat), ∀ (offset : RxDBVerifySpecification.Healthy.IsoOffset), ∀ (yearValid : And (@LE.le.{0} Nat instLENat (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) year) (@LE.le.{0} Nat instLENat year (@OfNat.ofNat.{0} Nat (nat_lit 9999) (instOfNatNat (nat_lit 9999))))), ∀ (monthValid : And (@LE.le.{0} Nat instLENat (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) month) (@LE.le.{0} Nat instLENat month (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12))))), ∀ (dayValid : And (@LE.le.{0} Nat instLENat (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) day) (@LE.le.{0} Nat instLENat day (RxDBVerifySpecification.Healthy.daysInMonth year month))), ∀ (hourValid : @LT.lt.{0} Nat instLTNat hour (@OfNat.ofNat.{0} Nat (nat_lit 24) (instOfNatNat (nat_lit 24)))), ∀ (minuteValid : @LT.lt.{0} Nat instLTNat minute (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60)))), ∀ (secondValid : @LT.lt.{0} Nat instLTNat second (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60)))), ∀ (fracLenValid : @LE.le.{0} Nat instLENat (@List.length.{0} Nat fracDigits) (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7)))), ∀ (fracDigitsValid : ∀ (d : Nat), @Membership.mem.{0, 0} Nat (List.{0} Nat) (@List.instMembership.{0} Nat) fracDigits d → @LT.lt.{0} Nat instLTNat d (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10)))), ∀ (offsetValid : RxDBVerifySpecification.Healthy.IsoOffset.valid offset), ∀ (utcInRange : let localSec : Int := Int.ofNat (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (RxDBVerifySpecification.Healthy.daysBeforeYear year) (RxDBVerifySpecification.Healthy.daysBeforeMonth year month)) (@HSub.hSub.{0, 0, 0} Nat Nat Nat (@instHSub.{0} Nat instSubNat) day (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))))) (@OfNat.ofNat.{0} Nat (nat_lit 86400) (instOfNatNat (nat_lit 86400)))) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) hour (@OfNat.ofNat.{0} Nat (nat_lit 3600) (instOfNatNat (nat_lit 3600))))) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) minute (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60))))) second); let utcSec : Int := @HSub.hSub.{0, 0, 0} Int Int Int (@instHSub.{0} Int Int.instSub) localSec (RxDBVerifySpecification.Healthy.IsoOffset.offsetSeconds offset); And (@LE.le.{0} Int Int.instLEInt (@OfNat.ofNat.{0} Int (nat_lit 0) (@instOfNat (nat_lit 0))) utcSec) (@LE.le.{0} Int Int.instLEInt utcSec (Int.ofNat RxDBVerifySpecification.Healthy.maxUtcSeconds))), RxDBVerifySpecification.Healthy.CalendarInstant
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset
| 
| An inductive type. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### RxDBVerifySpecification.Healthy.IsoOffset.utc
| 
| ```lean
| ∀ (upper : Bool), RxDBVerifySpecification.Healthy.IsoOffset
| ```
| 
| #### RxDBVerifySpecification.Healthy.IsoOffset.signed
| 
| ```lean
| ∀ (positive : Bool), ∀ (hours : Nat), ∀ (minutes : Nat), RxDBVerifySpecification.Healthy.IsoOffset
| ```
| 
| ### RxDBVerifySpecification.Healthy.daysInMonth
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (y : Nat), ∀ (m : Nat), Nat
| ```
| 
| Its value:
| 
| ```lean
| fun (y : Nat) => fun (m : Nat) => RxDBVerifySpecification.Healthy.daysInMonth.match_1.{1} (fun (x : Nat) => Nat) m (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 29) (instOfNatNat (nat_lit 29))) (@OfNat.ofNat.{0} Nat (nat_lit 28) (instOfNatNat (nat_lit 28)))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 30) (instOfNatNat (nat_lit 30))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 30) (instOfNatNat (nat_lit 30))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 30) (instOfNatNat (nat_lit 30))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 30) (instOfNatNat (nat_lit 30))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun (x : Nat) => @OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))
| ```
| 
| ### RxDBVerifySpecification.Healthy.daysInMonth.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : Nat → Sort u_1), ∀ (m : Nat), ∀ (h_1 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1)))), ∀ (h_2 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2)))), ∀ (h_3 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 3) (instOfNatNat (nat_lit 3)))), ∀ (h_4 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4)))), ∀ (h_5 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 5) (instOfNatNat (nat_lit 5)))), ∀ (h_6 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 6) (instOfNatNat (nat_lit 6)))), ∀ (h_7 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7)))), ∀ (h_8 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 8) (instOfNatNat (nat_lit 8)))), ∀ (h_9 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 9) (instOfNatNat (nat_lit 9)))), ∀ (h_10 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10)))), ∀ (h_11 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 11) (instOfNatNat (nat_lit 11)))), ∀ (h_12 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12)))), ∀ (h_13 : ∀ (x : Nat), motive x), motive m
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : Nat → Sort u_1) => fun (m : Nat) => fun (h_1 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1)))) => fun (h_2 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2)))) => fun (h_3 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 3) (instOfNatNat (nat_lit 3)))) => fun (h_4 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4)))) => fun (h_5 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 5) (instOfNatNat (nat_lit 5)))) => fun (h_6 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 6) (instOfNatNat (nat_lit 6)))) => fun (h_7 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7)))) => fun (h_8 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 8) (instOfNatNat (nat_lit 8)))) => fun (h_9 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 9) (instOfNatNat (nat_lit 9)))) => fun (h_10 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10)))) => fun (h_11 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 11) (instOfNatNat (nat_lit 11)))) => fun (h_12 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12)))) => fun (h_13 : ∀ (x : Nat), motive x) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) (fun (x : Nat) => motive x) (h_1 Unit.unit) m) (fun (x : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) (fun (x_1 : Nat) => motive x_1) (h_2 Unit.unit) m) (fun (x_1 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 3) (instOfNatNat (nat_lit 3)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 3) (instOfNatNat (nat_lit 3)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 3) (instOfNatNat (nat_lit 3))) (fun (x_2 : Nat) => motive x_2) (h_3 Unit.unit) m) (fun (x_2 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 3) (instOfNatNat (nat_lit 3))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4))) (fun (x_3 : Nat) => motive x_3) (h_4 Unit.unit) m) (fun (x_3 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 5) (instOfNatNat (nat_lit 5)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 5) (instOfNatNat (nat_lit 5)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 5) (instOfNatNat (nat_lit 5))) (fun (x_4 : Nat) => motive x_4) (h_5 Unit.unit) m) (fun (x_4 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 5) (instOfNatNat (nat_lit 5))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 6) (instOfNatNat (nat_lit 6)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 6) (instOfNatNat (nat_lit 6)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 6) (instOfNatNat (nat_lit 6))) (fun (x_5 : Nat) => motive x_5) (h_6 Unit.unit) m) (fun (x_5 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 6) (instOfNatNat (nat_lit 6))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7))) (fun (x_6 : Nat) => motive x_6) (h_7 Unit.unit) m) (fun (x_6 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 8) (instOfNatNat (nat_lit 8)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 8) (instOfNatNat (nat_lit 8)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 8) (instOfNatNat (nat_lit 8))) (fun (x_7 : Nat) => motive x_7) (h_8 Unit.unit) m) (fun (x_7 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 8) (instOfNatNat (nat_lit 8))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 9) (instOfNatNat (nat_lit 9)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 9) (instOfNatNat (nat_lit 9)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 9) (instOfNatNat (nat_lit 9))) (fun (x_8 : Nat) => motive x_8) (h_9 Unit.unit) m) (fun (x_8 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 9) (instOfNatNat (nat_lit 9))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10))) (fun (x_9 : Nat) => motive x_9) (h_10 Unit.unit) m) (fun (x_9 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 11) (instOfNatNat (nat_lit 11)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 11) (instOfNatNat (nat_lit 11)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 11) (instOfNatNat (nat_lit 11))) (fun (x_10 : Nat) => motive x_10) (h_11 Unit.unit) m) (fun (x_10 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 11) (instOfNatNat (nat_lit 11))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12))) (fun (x_11 : Nat) => motive x_11) (h_12 Unit.unit) m) (fun (x_11 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12))))) => h_13 m))))))))))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.isLeapYear
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (y : Nat), Bool
| ```
| 
| Its value:
| 
| ```lean
| fun (y : Nat) => Bool.and (@BEq.beq.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (@HMod.hMod.{0, 0, 0} Nat Nat Nat (@instHMod.{0} Nat Nat.instMod) y (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4)))) (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))) (Bool.or (@bne.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (@HMod.hMod.{0, 0, 0} Nat Nat Nat (@instHMod.{0} Nat Nat.instMod) y (@OfNat.ofNat.{0} Nat (nat_lit 100) (instOfNatNat (nat_lit 100)))) (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))) (@BEq.beq.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (@HMod.hMod.{0, 0, 0} Nat Nat Nat (@instHMod.{0} Nat Nat.instMod) y (@OfNat.ofNat.{0} Nat (nat_lit 400) (instOfNatNat (nat_lit 400)))) (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset.valid
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| RxDBVerifySpecification.Healthy.IsoOffset → Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (x : RxDBVerifySpecification.Healthy.IsoOffset) => RxDBVerifySpecification.Healthy.IsoOffset.valid.match_1.{1} (fun (x_1 : RxDBVerifySpecification.Healthy.IsoOffset) => Prop) x (fun (upper : Bool) => True) (fun (positive : Bool) => fun (h : Nat) => fun (m : Nat) => And (@LT.lt.{0} Nat instLTNat m (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60)))) (Or (@LT.lt.{0} Nat instLTNat h (@OfNat.ofNat.{0} Nat (nat_lit 14) (instOfNatNat (nat_lit 14)))) (And (@Eq.{1} Nat h (@OfNat.ofNat.{0} Nat (nat_lit 14) (instOfNatNat (nat_lit 14)))) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset.valid.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : RxDBVerifySpecification.Healthy.IsoOffset → Sort u_1), ∀ (x : RxDBVerifySpecification.Healthy.IsoOffset), ∀ (h_1 : ∀ (upper : Bool), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc upper)), ∀ (h_2 : ∀ (positive : Bool), ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed positive h m)), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : RxDBVerifySpecification.Healthy.IsoOffset → Sort u_1) => fun (x : RxDBVerifySpecification.Healthy.IsoOffset) => fun (h_1 : ∀ (upper : Bool), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc upper)) => fun (h_2 : ∀ (positive : Bool), ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed positive h m)) => @RxDBVerifySpecification.Healthy.IsoOffset.casesOn.{u_1} (fun (x_1 : RxDBVerifySpecification.Healthy.IsoOffset) => motive x_1) x (fun (upper : Bool) => h_1 upper) (fun (positive : Bool) => fun (hours : Nat) => fun (minutes : Nat) => h_2 positive hours minutes)
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset.casesOn
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {motive : ∀ (t : RxDBVerifySpecification.Healthy.IsoOffset), Sort u}, ∀ (t : RxDBVerifySpecification.Healthy.IsoOffset), ∀ (utc : ∀ (upper : Bool), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc upper)), ∀ (signed : ∀ (positive : Bool), ∀ (hours : Nat), ∀ (minutes : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed positive hours minutes)), motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {motive : ∀ (t : RxDBVerifySpecification.Healthy.IsoOffset), Sort u} => fun (t : RxDBVerifySpecification.Healthy.IsoOffset) => fun (utc : ∀ (upper : Bool), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc upper)) => fun (signed : ∀ (positive : Bool), ∀ (hours : Nat), ∀ (minutes : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed positive hours minutes)) => @RxDBVerifySpecification.Healthy.IsoOffset.rec.{u} motive (fun (upper : Bool) => utc upper) (fun (positive : Bool) => fun (hours : Nat) => fun (minutes : Nat) => signed positive hours minutes) t
| ```
| 
| ### RxDBVerifySpecification.Healthy.daysBeforeYear
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (y : Nat), Nat
| ```
| 
| Its value:
| 
| ```lean
| fun (y : Nat) => have prev : Nat := @HSub.hSub.{0, 0, 0} Nat Nat Nat (@instHSub.{0} Nat instSubNat) y (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))); @HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HSub.hSub.{0, 0, 0} Nat Nat Nat (@instHSub.{0} Nat instSubNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) prev (@OfNat.ofNat.{0} Nat (nat_lit 365) (instOfNatNat (nat_lit 365)))) (@HDiv.hDiv.{0, 0, 0} Nat Nat Nat (@instHDiv.{0} Nat Nat.instDiv) prev (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4))))) (@HDiv.hDiv.{0, 0, 0} Nat Nat Nat (@instHDiv.{0} Nat Nat.instDiv) prev (@OfNat.ofNat.{0} Nat (nat_lit 100) (instOfNatNat (nat_lit 100))))) (@HDiv.hDiv.{0, 0, 0} Nat Nat Nat (@instHDiv.{0} Nat Nat.instDiv) prev (@OfNat.ofNat.{0} Nat (nat_lit 400) (instOfNatNat (nat_lit 400))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.daysBeforeMonth
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (y : Nat), ∀ (m : Nat), Nat
| ```
| 
| Its value:
| 
| ```lean
| fun (y : Nat) => fun (m : Nat) => RxDBVerifySpecification.Healthy.daysInMonth.match_1.{1} (fun (x : Nat) => Nat) m (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60))) (@OfNat.ofNat.{0} Nat (nat_lit 59) (instOfNatNat (nat_lit 59)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 91) (instOfNatNat (nat_lit 91))) (@OfNat.ofNat.{0} Nat (nat_lit 90) (instOfNatNat (nat_lit 90)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 121) (instOfNatNat (nat_lit 121))) (@OfNat.ofNat.{0} Nat (nat_lit 120) (instOfNatNat (nat_lit 120)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 152) (instOfNatNat (nat_lit 152))) (@OfNat.ofNat.{0} Nat (nat_lit 151) (instOfNatNat (nat_lit 151)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 182) (instOfNatNat (nat_lit 182))) (@OfNat.ofNat.{0} Nat (nat_lit 181) (instOfNatNat (nat_lit 181)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 213) (instOfNatNat (nat_lit 213))) (@OfNat.ofNat.{0} Nat (nat_lit 212) (instOfNatNat (nat_lit 212)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 244) (instOfNatNat (nat_lit 244))) (@OfNat.ofNat.{0} Nat (nat_lit 243) (instOfNatNat (nat_lit 243)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 274) (instOfNatNat (nat_lit 274))) (@OfNat.ofNat.{0} Nat (nat_lit 273) (instOfNatNat (nat_lit 273)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 305) (instOfNatNat (nat_lit 305))) (@OfNat.ofNat.{0} Nat (nat_lit 304) (instOfNatNat (nat_lit 304)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 335) (instOfNatNat (nat_lit 335))) (@OfNat.ofNat.{0} Nat (nat_lit 334) (instOfNatNat (nat_lit 334)))) (fun (x : Nat) => @OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset.offsetSeconds
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| RxDBVerifySpecification.Healthy.IsoOffset → Int
| ```
| 
| Its value:
| 
| ```lean
| fun (x : RxDBVerifySpecification.Healthy.IsoOffset) => RxDBVerifySpecification.Healthy.IsoOffset.offsetSeconds.match_1.{1} (fun (x_1 : RxDBVerifySpecification.Healthy.IsoOffset) => Int) x (fun (upper : Bool) => @OfNat.ofNat.{0} Int (nat_lit 0) (@instOfNat (nat_lit 0))) (fun (h : Nat) => fun (m : Nat) => Int.ofNat (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) h (@OfNat.ofNat.{0} Nat (nat_lit 3600) (instOfNatNat (nat_lit 3600)))) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) m (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60)))))) (fun (h : Nat) => fun (m : Nat) => @Neg.neg.{0} Int Int.instNegInt (Int.ofNat (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) h (@OfNat.ofNat.{0} Nat (nat_lit 3600) (instOfNatNat (nat_lit 3600)))) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) m (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60)))))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset.offsetSeconds.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : RxDBVerifySpecification.Healthy.IsoOffset → Sort u_1), ∀ (x : RxDBVerifySpecification.Healthy.IsoOffset), ∀ (h_1 : ∀ (upper : Bool), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc upper)), ∀ (h_2 : ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed Bool.true h m)), ∀ (h_3 : ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed Bool.false h m)), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : RxDBVerifySpecification.Healthy.IsoOffset → Sort u_1) => fun (x : RxDBVerifySpecification.Healthy.IsoOffset) => fun (h_1 : ∀ (upper : Bool), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc upper)) => fun (h_2 : ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed Bool.true h m)) => fun (h_3 : ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed Bool.false h m)) => @RxDBVerifySpecification.Healthy.IsoOffset.casesOn.{u_1} (fun (x_1 : RxDBVerifySpecification.Healthy.IsoOffset) => motive x_1) x (fun (upper : Bool) => h_1 upper) (fun (positive : Bool) => fun (hours : Nat) => fun (minutes : Nat) => @Bool.casesOn.{u_1} (fun (x_1 : Bool) => motive (RxDBVerifySpecification.Healthy.IsoOffset.signed x_1 hours minutes)) positive (h_3 hours minutes) (h_2 hours minutes))
| ```
| 
| ### RxDBVerifySpecification.Healthy.maxUtcSeconds
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| Nat
| ```
| 
| Its value:
| 
| ```lean
| @OfNat.ofNat.{0} Nat (nat_lit 315537897599) (instOfNatNat (nat_lit 315537897599))
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.format
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (inst : RxDBVerifySpecification.Healthy.CalendarInstant), String
| ```
| 
| Its value:
| 
| ```lean
| fun (inst : RxDBVerifySpecification.Healthy.CalendarInstant) => String.ofList (RxDBVerifySpecification.Healthy.CalendarInstant.formatChars inst)
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.formatChars
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (inst : RxDBVerifySpecification.Healthy.CalendarInstant), List.{0} Char
| ```
| 
| Its value:
| 
| ```lean
| fun (inst : RxDBVerifySpecification.Healthy.CalendarInstant) => have fracPart : List.{0} Char := RxDBVerifySpecification.Healthy.CalendarInstant.formatChars.match_1.{1} (fun (x : List.{0} Nat) => List.{0} Char) (RxDBVerifySpecification.Healthy.CalendarInstant.fracDigits inst) (fun («_» : Unit) => @List.nil.{0} Char) (fun (ds : List.{0} Nat) => @List.cons.{0} Char (Char.ofNat (nat_lit 46)) (@List.map.{0, 0} Nat Char RxDBVerifySpecification.Healthy.digitChar ds)); @HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4))) (RxDBVerifySpecification.Healthy.CalendarInstant.year inst)) (@List.cons.{0} Char (Char.ofNat (nat_lit 45)) (@List.nil.{0} Char))) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) (RxDBVerifySpecification.Healthy.CalendarInstant.month inst))) (@List.cons.{0} Char (Char.ofNat (nat_lit 45)) (@List.nil.{0} Char))) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) (RxDBVerifySpecification.Healthy.CalendarInstant.day inst))) (@List.cons.{0} Char (@ite.{1} Char (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.CalendarInstant.upperT inst) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.CalendarInstant.upperT inst) Bool.true) (Char.ofNat (nat_lit 84)) (Char.ofNat (nat_lit 116))) (@List.nil.{0} Char))) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) (RxDBVerifySpecification.Healthy.CalendarInstant.hour inst))) (@List.cons.{0} Char (Char.ofNat (nat_lit 58)) (@List.nil.{0} Char))) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) (RxDBVerifySpecification.Healthy.CalendarInstant.minute inst))) (@List.cons.{0} Char (Char.ofNat (nat_lit 58)) (@List.nil.{0} Char))) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) (RxDBVerifySpecification.Healthy.CalendarInstant.second inst))) fracPart) (RxDBVerifySpecification.Healthy.IsoOffset.formatChars (RxDBVerifySpecification.Healthy.CalendarInstant.offset inst))
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.formatChars.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : List.{0} Nat → Sort u_1), ∀ (x : List.{0} Nat), ∀ (h_1 : ∀ («_» : Unit), motive (@List.nil.{0} Nat)), ∀ (h_2 : ∀ (ds : List.{0} Nat), motive ds), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : List.{0} Nat → Sort u_1) => fun (x : List.{0} Nat) => fun (h_1 : ∀ («_» : Unit), motive (@List.nil.{0} Nat)) => fun (h_2 : ∀ (ds : List.{0} Nat), motive ds) => @RxDBVerifySpecification.Healthy.CalendarInstant.formatChars._sparseCasesOn_1.{u_1, 0} Nat (fun (x_1 : List.{0} Nat) => motive x_1) x (h_1 Unit.unit) (fun (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{0} Nat x)) => h_2 x)
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.formatChars._sparseCasesOn_1
| 
| A definition. It has the universe parameters u_1, u, in that order. Its type:
| 
| ```lean
| ∀ {α : Type u}, ∀ {motive : ∀ (t : List.{u} α), Sort u_1}, ∀ (t : List.{u} α), ∀ (nil : motive (@List.nil.{u} α)), (∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α t)), motive t) → motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {α : Type u} => fun {motive : ∀ (t : List.{u} α), Sort u_1} => fun (t : List.{u} α) => fun (nil : motive (@List.nil.{u} α)) => @List.rec.{u_1, u} α (fun (x : List.{u} α) => (∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α x)), motive x) → motive x) (fun («else» : ∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α (@List.nil.{u} α))), motive (@List.nil.{u} α)) => nil) (fun (head : α) => fun (tail : List.{u} α) => fun (tail_ih : (∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α tail)), motive tail) → motive tail) => fun («else» : ∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α (@List.cons.{u} α head tail))), motive (@List.cons.{u} α head tail)) => «else» (@Nat.ne_of_beq_eq_false (Nat.land (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) (Nat.shiftRight (nat_lit 1) (nat_lit 1))) (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) (@Eq.refl.{1} Bool Bool.false))) t
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.fracDigits
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 8, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), List.{0} Nat
| ```
| 
| ### RxDBVerifySpecification.Healthy.digitChar
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (d : Nat), Char
| ```
| 
| Its value:
| 
| ```lean
| fun (d : Nat) => Char.ofNat (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (Char.toNat (Char.ofNat (nat_lit 48))) d)
| ```
| 
| ### RxDBVerifySpecification.Healthy.formatFixedDigits
| 
| A definition by structural recursion. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (width : Nat), ∀ (value : Nat), List.{0} Char
| ```
| 
| Its value is not printed: Lean compiles a definition by recursion into a term its syntax cannot write. In its place is the equation Lean proves for it, `RxDBVerifySpecification.Healthy.formatFixedDigits.eq_def`, which Lean's kernel checked, stating its value at every argument:
| 
| ```lean
| ∀ (width : Nat), ∀ (value : Nat), @Eq.{1} (List.{0} Char) (RxDBVerifySpecification.Healthy.formatFixedDigits width value) (RxDBVerifySpecification.Healthy.formatFixedDigits.match_1.{1} (fun (x : Nat) => List.{0} Char) width (fun («_» : Unit) => @List.nil.{0} Char) (fun (w : Nat) => @HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (RxDBVerifySpecification.Healthy.formatFixedDigits w (@HDiv.hDiv.{0, 0, 0} Nat Nat Nat (@instHDiv.{0} Nat Nat.instDiv) value (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10))))) (@List.cons.{0} Char (RxDBVerifySpecification.Healthy.digitChar (@HMod.hMod.{0, 0, 0} Nat Nat Nat (@instHMod.{0} Nat Nat.instMod) value (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10))))) (@List.nil.{0} Char))))
| ```
| 
| The equation determines RxDBVerifySpecification.Healthy.formatFixedDigits: Lean accepts a definition by structural recursion only when the right of the equation uses the values of RxDBVerifySpecification.Healthy.formatFixedDigits, and of any function defined together with it, only at structural subterms of the arguments it recurses on, so only one function, or family of functions defined together, satisfies their equations. RxDBVerifySpecification.Healthy.formatFixedDigits and its equation rest on no axiom but Lean's own.
| 
| ### RxDBVerifySpecification.Healthy.formatFixedDigits.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : Nat → Sort u_1), ∀ (width : Nat), ∀ (h_1 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))), ∀ (h_2 : ∀ (w : Nat), motive (Nat.succ w)), motive width
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : Nat → Sort u_1) => fun (width : Nat) => fun (h_1 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))) => fun (h_2 : ∀ (w : Nat), motive (Nat.succ w)) => @Nat.casesOn.{u_1} (fun (x : Nat) => motive x) width (h_1 Unit.unit) (fun (n : Nat) => h_2 n)
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.year
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 1, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.month
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 2, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.day
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 3, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.upperT
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 4, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), Bool
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.hour
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 5, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.minute
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 6, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.second
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 7, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset.formatChars
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| RxDBVerifySpecification.Healthy.IsoOffset → List.{0} Char
| ```
| 
| Its value:
| 
| ```lean
| fun (x : RxDBVerifySpecification.Healthy.IsoOffset) => RxDBVerifySpecification.Healthy.IsoOffset.formatChars.match_1.{1} (fun (x_1 : RxDBVerifySpecification.Healthy.IsoOffset) => List.{0} Char) x (fun («_» : Unit) => @List.cons.{0} Char (Char.ofNat (nat_lit 90)) (@List.nil.{0} Char)) (fun («_» : Unit) => @List.cons.{0} Char (Char.ofNat (nat_lit 122)) (@List.nil.{0} Char)) (fun (positive : Bool) => fun (h : Nat) => fun (m : Nat) => @List.cons.{0} Char (@ite.{1} Char (@Eq.{1} Bool positive Bool.true) (instDecidableEqBool positive Bool.true) (Char.ofNat (nat_lit 43)) (Char.ofNat (nat_lit 45))) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) h) (@List.cons.{0} Char (Char.ofNat (nat_lit 58)) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) m))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset.formatChars.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : RxDBVerifySpecification.Healthy.IsoOffset → Sort u_1), ∀ (x : RxDBVerifySpecification.Healthy.IsoOffset), ∀ (h_1 : ∀ («_» : Unit), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc Bool.true)), ∀ (h_2 : ∀ («_» : Unit), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc Bool.false)), ∀ (h_3 : ∀ (positive : Bool), ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed positive h m)), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : RxDBVerifySpecification.Healthy.IsoOffset → Sort u_1) => fun (x : RxDBVerifySpecification.Healthy.IsoOffset) => fun (h_1 : ∀ («_» : Unit), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc Bool.true)) => fun (h_2 : ∀ («_» : Unit), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc Bool.false)) => fun (h_3 : ∀ (positive : Bool), ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed positive h m)) => @RxDBVerifySpecification.Healthy.IsoOffset.casesOn.{u_1} (fun (x_1 : RxDBVerifySpecification.Healthy.IsoOffset) => motive x_1) x (fun (upper : Bool) => @Bool.casesOn.{u_1} (fun (x_1 : Bool) => motive (RxDBVerifySpecification.Healthy.IsoOffset.utc x_1)) upper (h_2 Unit.unit) (h_1 Unit.unit)) (fun (positive : Bool) => fun (hours : Nat) => fun (minutes : Nat) => h_3 positive hours minutes)
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.offset
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 9, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), RxDBVerifySpecification.Healthy.IsoOffset
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.utcTicks
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (inst : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| Its value:
| 
| ```lean
| fun (inst : RxDBVerifySpecification.Healthy.CalendarInstant) => @HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) (RxDBVerifySpecification.Healthy.CalendarInstant.utcSeconds inst) (@OfNat.ofNat.{0} Nat (nat_lit 10000000) (instOfNatNat (nat_lit 10000000)))) (RxDBVerifySpecification.Healthy.fracDigitsToTicks (RxDBVerifySpecification.Healthy.CalendarInstant.fracDigits inst))
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.utcSeconds
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (inst : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| Its value:
| 
| ```lean
| fun (inst : RxDBVerifySpecification.Healthy.CalendarInstant) => have localSec : Int := Int.ofNat (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (RxDBVerifySpecification.Healthy.daysBeforeYear (RxDBVerifySpecification.Healthy.CalendarInstant.year inst)) (RxDBVerifySpecification.Healthy.daysBeforeMonth (RxDBVerifySpecification.Healthy.CalendarInstant.year inst) (RxDBVerifySpecification.Healthy.CalendarInstant.month inst))) (@HSub.hSub.{0, 0, 0} Nat Nat Nat (@instHSub.{0} Nat instSubNat) (RxDBVerifySpecification.Healthy.CalendarInstant.day inst) (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))))) (@OfNat.ofNat.{0} Nat (nat_lit 86400) (instOfNatNat (nat_lit 86400)))) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) (RxDBVerifySpecification.Healthy.CalendarInstant.hour inst) (@OfNat.ofNat.{0} Nat (nat_lit 3600) (instOfNatNat (nat_lit 3600))))) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) (RxDBVerifySpecification.Healthy.CalendarInstant.minute inst) (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60))))) (RxDBVerifySpecification.Healthy.CalendarInstant.second inst)); Int.toNat (@HSub.hSub.{0, 0, 0} Int Int Int (@instHSub.{0} Int Int.instSub) localSec (RxDBVerifySpecification.Healthy.IsoOffset.offsetSeconds (RxDBVerifySpecification.Healthy.CalendarInstant.offset inst)))
| ```
| 
| ### RxDBVerifySpecification.Healthy.fracDigitsToTicks
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (ds : List.{0} Nat), Nat
| ```
| 
| Its value:
| 
| ```lean
| fun (ds : List.{0} Nat) => RxDBVerifySpecification.Healthy.fracTicksGo (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0))) (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7))) ds
| ```
| 
| ### RxDBVerifySpecification.Healthy.fracTicksGo
| 
| A definition by structural recursion. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (acc : Nat), ∀ (rem : Nat), List.{0} Nat → Nat
| ```
| 
| Its value is not printed: Lean compiles a definition by recursion into a term its syntax cannot write. In its place is the equation Lean proves for it, `RxDBVerifySpecification.Healthy.fracTicksGo.eq_def`, which Lean's kernel checked, stating its value at every argument:
| 
| ```lean
| ∀ (acc : Nat), ∀ (rem : Nat), ∀ (x : List.{0} Nat), @Eq.{1} Nat (RxDBVerifySpecification.Healthy.fracTicksGo acc rem x) (RxDBVerifySpecification.Healthy.fracTicksGo.match_1.{1} (fun (x_1 : List.{0} Nat) => Nat) x (fun («_» : Unit) => @HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) acc (@HPow.hPow.{0, 0, 0} Nat Nat Nat (@instHPow.{0, 0} Nat Nat (@instPowNat.{0} Nat instNatPowNat)) (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10))) rem)) (fun (d : Nat) => fun (ds : List.{0} Nat) => RxDBVerifySpecification.Healthy.formatFixedDigits.match_1.{1} (fun (x_1 : Nat) => Nat) rem (fun («_» : Unit) => acc) (fun (r : Nat) => RxDBVerifySpecification.Healthy.fracTicksGo (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) acc (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10)))) d) r ds)))
| ```
| 
| The equation determines RxDBVerifySpecification.Healthy.fracTicksGo: Lean accepts a definition by structural recursion only when the right of the equation uses the values of RxDBVerifySpecification.Healthy.fracTicksGo, and of any function defined together with it, only at structural subterms of the arguments it recurses on, so only one function, or family of functions defined together, satisfies their equations. RxDBVerifySpecification.Healthy.fracTicksGo and its equation rest on no axiom but Lean's own.
| 
| ### RxDBVerifySpecification.Healthy.fracTicksGo.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : List.{0} Nat → Sort u_1), ∀ (x : List.{0} Nat), ∀ (h_1 : ∀ («_» : Unit), motive (@List.nil.{0} Nat)), ∀ (h_2 : ∀ (d : Nat), ∀ (ds : List.{0} Nat), motive (@List.cons.{0} Nat d ds)), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : List.{0} Nat → Sort u_1) => fun (x : List.{0} Nat) => fun (h_1 : ∀ («_» : Unit), motive (@List.nil.{0} Nat)) => fun (h_2 : ∀ (d : Nat), ∀ (ds : List.{0} Nat), motive (@List.cons.{0} Nat d ds)) => @List.casesOn.{u_1, 0} Nat (fun (x_1 : List.{0} Nat) => motive x_1) x (h_1 Unit.unit) (fun (head : Nat) => fun (tail : List.{0} Nat) => h_2 head tail)
| ```
| 
| ### RxDBVerifySpecification.Healthy.HealthyIso8601
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (s : String), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (s : String) => @Exists.{1} RxDBVerifySpecification.Healthy.CalendarInstant (fun (inst : RxDBVerifySpecification.Healthy.CalendarInstant) => @Eq.{1} String (RxDBVerifySpecification.Healthy.CalendarInstant.format inst) s)
| ```
| 
| ### LeanIntent.IntentRecord.Meets
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => And (@LeanIntent.IntentRecord.Dom.{u} W r w) (@LeanIntent.IntentRecord.Props.{u} W r w)
| ```
| 
| ### LeanIntent.IntentRecord
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.IntentRecord.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (shape : LeanIntent.Shape.{u} W), ∀ (dom : List.{u} (LeanIntent.Clause.{u} W)), ∀ (props : List.{u} (LeanIntent.Clause.{u} W)), ∀ (vocab : List.{u + 1} LeanIntent.Pred.{u}), LeanIntent.IntentRecord.{u} W
| ```
| 
| ### LeanIntent.Clause
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Clause.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (holds : W → Prop), LeanIntent.Clause.{u} W
| ```
| 
| ### LeanIntent.Pred
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Pred.mk
| 
| ```lean
| ∀ (name : String), ∀ (Arg : Type u), ∀ (holds : Arg → Prop), LeanIntent.Pred.{u}
| ```
| 
| ### LeanIntent.IntentRecord.Dom
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (d : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.dom.{u} W r) d → @LeanIntent.Clause.holds.{u} W d w
| ```
| 
| ### LeanIntent.IntentRecord.dom
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Clause.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Clause's constructor, of its argument number 2, a value of LeanIntent.Clause. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Clause.{u} W), W → Prop
| ```
| 
| ### LeanIntent.IntentRecord.Props
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (p : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.props.{u} W r) p → @LeanIntent.Clause.holds.{u} W p w
| ```
| 
| ### LeanIntent.IntentRecord.props
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Consequence.HoldsOf
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (c : LeanIntent.Consequence.{u} W), ∀ (r : LeanIntent.IntentRecord.{u} W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (c : LeanIntent.Consequence.{u} W) => fun (r : LeanIntent.IntentRecord.{u} W) => LeanIntent.Consequence.HoldsOf.match_1.{1} (fun (x : LeanIntent.Consequence.Kind) => Prop) (@LeanIntent.Consequence.kind.{u} W c) (fun («_» : Unit) => ∀ (w : W), @LeanIntent.IntentRecord.Meets.{u} W r w → @LeanIntent.Consequence.holds.{u} W c w) (fun («_» : Unit) => @LeanIntent.HasInstance.{u + 1} W (fun (w : W) => And (@LeanIntent.IntentRecord.Meets.{u} W r w) (@LeanIntent.Consequence.holds.{u} W c w)))
| ```
| 
| ### LeanIntent.Consequence
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (kind : LeanIntent.Consequence.Kind), ∀ (holds : W → Prop), LeanIntent.Consequence.{u} W
| ```
| 
| ### LeanIntent.Consequence.Kind
| 
| An inductive type. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.Kind.entailment
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| #### LeanIntent.Consequence.Kind.possibility
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.HoldsOf.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : LeanIntent.Consequence.Kind → Sort u_1), ∀ (x : LeanIntent.Consequence.Kind), ∀ (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment), ∀ (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : LeanIntent.Consequence.Kind → Sort u_1) => fun (x : LeanIntent.Consequence.Kind) => fun (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment) => fun (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.casesOn.{u_1} (fun (x_1 : LeanIntent.Consequence.Kind) => motive x_1) x (h_1 Unit.unit) (h_2 Unit.unit)
| ```
| 
| ### LeanIntent.Consequence.Kind.casesOn
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u}, ∀ (t : LeanIntent.Consequence.Kind), ∀ (entailment : motive LeanIntent.Consequence.Kind.entailment), ∀ (possibility : motive LeanIntent.Consequence.Kind.possibility), motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u} => fun (t : LeanIntent.Consequence.Kind) => fun (entailment : motive LeanIntent.Consequence.Kind.entailment) => fun (possibility : motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.rec.{u} motive entailment possibility t
| ```
| 
| ### LeanIntent.Consequence.kind
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), W → Prop
| ```
| 
| ### LeanIntent.HasInstance
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ {α : Sort u_1}, ∀ (P : α → Prop), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {α : Sort u_1} => fun (P : α → Prop) => @Exists.{u_1} α (fun (a : α) => P a)
| ```
| 
| ## Lean's own libraries
| 
| The declarations of Lean's own libraries (Init, Std, Lean and Lake) are not printed: they are those of Lean 4.36.0, commit 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9, which made this text. A declaration is counted as Lean's own when Lean found the module that declares it in that release's library directory.
| 
consequence the record's plain restatement
shown as entailment
predicate 1
| the record, as its revision prints it
verdict confirmed
"##

@[expose] def iso8601LowerTAnswer : String := r##"lean-intent statement 1
kind answer
project rxdb-verify
id confirm-iso8601-lower-t-1
date 2026-12-15
words 1
| proceed per your recommendations. and yes i confirm.
by richard
as owner
record RxDBVerifySpecification.Records.iso8601Record
revision 874
| # The intent record RxDBVerifySpecification.Records.iso8601Record
| 
| Each statement is printed exactly: as Lean syntax that Lean elaborates back to the term its kernel checks, binder names and metadata aside, from the root namespace with nothing opened. The plain words after it are written by a model and are trusted, not proved.
| 
| ## Shape
| 
| ### The subject
| 
| ```lean
| LeanIntent.Shape.function.{0} String (fun (a : String) => Option.{0} Nat)
| ```
| 
| - **Requires:** A pure total function mapping every input String to Option Nat (some UTC ticks or none on rejection).
| - **Rules out:** Partial, effectful, or non-function subjects.
| - **Still allows:** Any total function of type String → Option Nat satisfying the stated property.
| - **Freedom O5 leaves:** Unique function up to extensional equality (O5 .eq).
| 
| ## Domain hypotheses
| 
| None.
| 
| ## Properties
| 
| ### parses exact 7-digit 100ns UTC ticks iff input is a valid in-range ISO-8601 timestamp
| 
| ```lean
| fun (f : String → Option.{0} Nat) => ∀ (s : String), RxDBVerifySpecification.Spec.Iso8601Spec s (f s)
| ```
| 
| - **Requires:** For every input string s and every natural number t, f s equals some t if and only if there exists a valid in-range CalendarInstant whose exact formatted representation is s and whose 100ns UTC ticks since 0001-01-01T00:00:00Z equal t. Valid timestamps use years 0001..9999, valid Gregorian month/day with leap years, 'T' or 't' separator, time 00:00:00..23:59:59, 0 to 7 fractional digits, 'Z'/'z' or signed ±HH:MM offset within ±14:00, and UTC seconds in 0..315537897599.
| - **Rules out:** Always-none refusal, refusing any healthy timestamp, accepting malformed dates, out-of-range offsets (> ±14:00), >7 fractional digits, leap seconds, out-of-range UTC shifts, or truncating sub-millisecond 100ns ticks.
| - **Still allows:** Only the unique total function matching Iso8601Spec at every input string.
| - **Freedom O5 leaves:** None: two functions meeting this record are extensionally equal (O5 .eq).
| 
| ## Vocabulary
| 
| ### Iso8601Spec, a predicate over `Prod.{0, 0} String (Option.{0} Nat)`
| 
| ```lean
| fun (p : Prod.{0, 0} String (Option.{0} Nat)) => RxDBVerifySpecification.Spec.Iso8601Spec (@Prod.fst.{0, 0} String (Option.{0} Nat) p) (@Prod.snd.{0, 0} String (Option.{0} Nat) p)
| ```
| 
| - **Requires:** Iso8601Spec s res holds iff for every Nat t, res = some t iff some valid CalendarInstant formats to s with utcTicks = t.
| - **Rules out:** Returning some t when no valid CalendarInstant formats to s with ticks t, or returning none when one exists.
| - **Still allows:** Exact bidirectional match between s, CalendarInstant.format, and CalendarInstant.utcTicks.
| - **Freedom O5 leaves:** Uniquely determines res for every s (iso8601Spec_unique).
| 
| ## Consequences
| 
| ### accepts_lowercase_t_separator, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : String → Option.{0} Nat) => @Eq.{1} (Option.{0} Nat) (f "2026-01-01t00:00:00Z") (@Option.some.{0} Nat (@OfNat.ofNat.{0} Nat (nat_lit 639028224000000000) (instOfNatNat (nat_lit 639028224000000000))))
| ```
| 
| - **Requires:** Every function meeting iso8601Record parses lowercase 't' date-time separator (RFC 3339 [Tt]) to the same 100ns UTC ticks as uppercase 'T'.
| - **Rules out:** Parsers requiring strict uppercase 'T' only (the Step 3 blind reading).
| - **Still allows:** RFC 3339 case-insensitive 'T'/'t' separator matching the prior trace validator.
| - **Freedom O5 leaves:** Fork for owner decision: keep RFC 3339 [Tt] or restrict to uppercase 'T' only.
| 
| ### healthy_inputs_parse_to_some, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : String → Option.{0} Nat) => ∀ (s : String), RxDBVerifySpecification.Healthy.HealthyIso8601 s → @Exists.{1} Nat (fun (t : Nat) => @Eq.{1} (Option.{0} Nat) (f s) (@Option.some.{0} Nat t))
| ```
| 
| - **Requires:** For every string s satisfying HealthyIso8601, every function meeting the record returns some t.
| - **Rules out:** Refusing any valid in-range ISO-8601 timestamp.
| - **Still allows:** Returning exact UTC ticks for every healthy timestamp.
| - **Freedom O5 leaves:** Exact ticks fixed by Iso8601Spec.
| 
| ### refusal_only_on_unhealthy_input, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : String → Option.{0} Nat) => ∀ (s : String), @Eq.{1} (Option.{0} Nat) (f s) (@Option.none.{0} Nat) → Not (RxDBVerifySpecification.Healthy.HealthyIso8601 s)
| ```
| 
| - **Requires:** For every string s, whenever a function meeting the record returns none, HealthyIso8601 s does not hold.
| - **Rules out:** Extra refusals on valid timestamps or always-refuse subjects.
| - **Still allows:** Refusal strictly on malformed or out-of-range inputs.
| - **Freedom O5 leaves:** Unhealthy inputs always return none.
| 
| ## Definitions the record's meaning reaches
| 
| These are not statements of the record: each is a declaration that a statement above depends on, or that says what it is for a subject to meet the record and for a consequence to hold of it as shown, with everything those depend on in turn. Each is printed in full: its type, a definition's value, or for a definition by structural or well-founded recursion the equation that determines it, and an inductive type's constructors, which for a structure are its fields; a theorem's proof and an opaque constant's value are not, since no term that uses them depends on more than their types. Their plain words are those of the statements that use them.
| 
| ### LeanIntent.Shape
| 
| An inductive type. It has the universe parameter u. Its type:
| 
| ```lean
| Type u → Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 1 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Shape.value
| 
| ```lean
| ∀ (W : Type u), LeanIntent.Shape.{u} W
| ```
| 
| #### LeanIntent.Shape.function
| 
| ```lean
| ∀ (A : Type u), ∀ (B : A → Type u), LeanIntent.Shape.{u} (∀ (x : A), B x)
| ```
| 
| #### LeanIntent.Shape.step
| 
| ```lean
| ∀ (S : Type u), LeanIntent.Shape.{u} (S → S)
| ```
| 
| #### LeanIntent.Shape.stepOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), LeanIntent.Shape.{u} (S → I → S)
| ```
| 
| #### LeanIntent.Shape.action
| 
| ```lean
| ∀ (S : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.actionOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → I → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.bundle
| 
| ```lean
| ∀ {W : Type u}, ∀ {D : Type u}, ∀ (data : W → D), ∀ (first : LeanIntent.Member.{u} W), ∀ (rest : List.{u + 1} (LeanIntent.Member.{u} W)), LeanIntent.Shape.{u} W
| ```
| 
| ### LeanIntent.Member
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Member.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (In : Type u), ∀ (Out : Type u), ∀ (get : W → In → Out), LeanIntent.Member.{u} W
| ```
| 
| ### RxDBVerifySpecification.Spec.Iso8601Spec
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (s : String), ∀ (res : Option.{0} Nat), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (s : String) => fun (res : Option.{0} Nat) => ∀ (t : Nat), Iff (@Eq.{1} (Option.{0} Nat) res (@Option.some.{0} Nat t)) (@Exists.{1} RxDBVerifySpecification.Healthy.CalendarInstant (fun (inst : RxDBVerifySpecification.Healthy.CalendarInstant) => And (@Eq.{1} String (RxDBVerifySpecification.Healthy.CalendarInstant.format inst) s) (@Eq.{1} Nat (RxDBVerifySpecification.Healthy.CalendarInstant.utcTicks inst) t)))
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### RxDBVerifySpecification.Healthy.CalendarInstant.mk
| 
| ```lean
| ∀ (year : Nat), ∀ (month : Nat), ∀ (day : Nat), ∀ (upperT : Bool), ∀ (hour : Nat), ∀ (minute : Nat), ∀ (second : Nat), ∀ (fracDigits : List.{0} Nat), ∀ (offset : RxDBVerifySpecification.Healthy.IsoOffset), ∀ (yearValid : And (@LE.le.{0} Nat instLENat (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) year) (@LE.le.{0} Nat instLENat year (@OfNat.ofNat.{0} Nat (nat_lit 9999) (instOfNatNat (nat_lit 9999))))), ∀ (monthValid : And (@LE.le.{0} Nat instLENat (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) month) (@LE.le.{0} Nat instLENat month (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12))))), ∀ (dayValid : And (@LE.le.{0} Nat instLENat (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) day) (@LE.le.{0} Nat instLENat day (RxDBVerifySpecification.Healthy.daysInMonth year month))), ∀ (hourValid : @LT.lt.{0} Nat instLTNat hour (@OfNat.ofNat.{0} Nat (nat_lit 24) (instOfNatNat (nat_lit 24)))), ∀ (minuteValid : @LT.lt.{0} Nat instLTNat minute (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60)))), ∀ (secondValid : @LT.lt.{0} Nat instLTNat second (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60)))), ∀ (fracLenValid : @LE.le.{0} Nat instLENat (@List.length.{0} Nat fracDigits) (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7)))), ∀ (fracDigitsValid : ∀ (d : Nat), @Membership.mem.{0, 0} Nat (List.{0} Nat) (@List.instMembership.{0} Nat) fracDigits d → @LT.lt.{0} Nat instLTNat d (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10)))), ∀ (offsetValid : RxDBVerifySpecification.Healthy.IsoOffset.valid offset), ∀ (utcInRange : let localSec : Int := Int.ofNat (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (RxDBVerifySpecification.Healthy.daysBeforeYear year) (RxDBVerifySpecification.Healthy.daysBeforeMonth year month)) (@HSub.hSub.{0, 0, 0} Nat Nat Nat (@instHSub.{0} Nat instSubNat) day (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))))) (@OfNat.ofNat.{0} Nat (nat_lit 86400) (instOfNatNat (nat_lit 86400)))) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) hour (@OfNat.ofNat.{0} Nat (nat_lit 3600) (instOfNatNat (nat_lit 3600))))) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) minute (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60))))) second); let utcSec : Int := @HSub.hSub.{0, 0, 0} Int Int Int (@instHSub.{0} Int Int.instSub) localSec (RxDBVerifySpecification.Healthy.IsoOffset.offsetSeconds offset); And (@LE.le.{0} Int Int.instLEInt (@OfNat.ofNat.{0} Int (nat_lit 0) (@instOfNat (nat_lit 0))) utcSec) (@LE.le.{0} Int Int.instLEInt utcSec (Int.ofNat RxDBVerifySpecification.Healthy.maxUtcSeconds))), RxDBVerifySpecification.Healthy.CalendarInstant
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset
| 
| An inductive type. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### RxDBVerifySpecification.Healthy.IsoOffset.utc
| 
| ```lean
| ∀ (upper : Bool), RxDBVerifySpecification.Healthy.IsoOffset
| ```
| 
| #### RxDBVerifySpecification.Healthy.IsoOffset.signed
| 
| ```lean
| ∀ (positive : Bool), ∀ (hours : Nat), ∀ (minutes : Nat), RxDBVerifySpecification.Healthy.IsoOffset
| ```
| 
| ### RxDBVerifySpecification.Healthy.daysInMonth
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (y : Nat), ∀ (m : Nat), Nat
| ```
| 
| Its value:
| 
| ```lean
| fun (y : Nat) => fun (m : Nat) => RxDBVerifySpecification.Healthy.daysInMonth.match_1.{1} (fun (x : Nat) => Nat) m (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 29) (instOfNatNat (nat_lit 29))) (@OfNat.ofNat.{0} Nat (nat_lit 28) (instOfNatNat (nat_lit 28)))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 30) (instOfNatNat (nat_lit 30))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 30) (instOfNatNat (nat_lit 30))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 30) (instOfNatNat (nat_lit 30))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 30) (instOfNatNat (nat_lit 30))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun (x : Nat) => @OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))
| ```
| 
| ### RxDBVerifySpecification.Healthy.daysInMonth.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : Nat → Sort u_1), ∀ (m : Nat), ∀ (h_1 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1)))), ∀ (h_2 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2)))), ∀ (h_3 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 3) (instOfNatNat (nat_lit 3)))), ∀ (h_4 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4)))), ∀ (h_5 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 5) (instOfNatNat (nat_lit 5)))), ∀ (h_6 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 6) (instOfNatNat (nat_lit 6)))), ∀ (h_7 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7)))), ∀ (h_8 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 8) (instOfNatNat (nat_lit 8)))), ∀ (h_9 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 9) (instOfNatNat (nat_lit 9)))), ∀ (h_10 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10)))), ∀ (h_11 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 11) (instOfNatNat (nat_lit 11)))), ∀ (h_12 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12)))), ∀ (h_13 : ∀ (x : Nat), motive x), motive m
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : Nat → Sort u_1) => fun (m : Nat) => fun (h_1 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1)))) => fun (h_2 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2)))) => fun (h_3 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 3) (instOfNatNat (nat_lit 3)))) => fun (h_4 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4)))) => fun (h_5 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 5) (instOfNatNat (nat_lit 5)))) => fun (h_6 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 6) (instOfNatNat (nat_lit 6)))) => fun (h_7 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7)))) => fun (h_8 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 8) (instOfNatNat (nat_lit 8)))) => fun (h_9 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 9) (instOfNatNat (nat_lit 9)))) => fun (h_10 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10)))) => fun (h_11 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 11) (instOfNatNat (nat_lit 11)))) => fun (h_12 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12)))) => fun (h_13 : ∀ (x : Nat), motive x) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) (fun (x : Nat) => motive x) (h_1 Unit.unit) m) (fun (x : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) (fun (x_1 : Nat) => motive x_1) (h_2 Unit.unit) m) (fun (x_1 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 3) (instOfNatNat (nat_lit 3)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 3) (instOfNatNat (nat_lit 3)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 3) (instOfNatNat (nat_lit 3))) (fun (x_2 : Nat) => motive x_2) (h_3 Unit.unit) m) (fun (x_2 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 3) (instOfNatNat (nat_lit 3))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4))) (fun (x_3 : Nat) => motive x_3) (h_4 Unit.unit) m) (fun (x_3 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 5) (instOfNatNat (nat_lit 5)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 5) (instOfNatNat (nat_lit 5)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 5) (instOfNatNat (nat_lit 5))) (fun (x_4 : Nat) => motive x_4) (h_5 Unit.unit) m) (fun (x_4 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 5) (instOfNatNat (nat_lit 5))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 6) (instOfNatNat (nat_lit 6)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 6) (instOfNatNat (nat_lit 6)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 6) (instOfNatNat (nat_lit 6))) (fun (x_5 : Nat) => motive x_5) (h_6 Unit.unit) m) (fun (x_5 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 6) (instOfNatNat (nat_lit 6))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7))) (fun (x_6 : Nat) => motive x_6) (h_7 Unit.unit) m) (fun (x_6 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 8) (instOfNatNat (nat_lit 8)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 8) (instOfNatNat (nat_lit 8)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 8) (instOfNatNat (nat_lit 8))) (fun (x_7 : Nat) => motive x_7) (h_8 Unit.unit) m) (fun (x_7 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 8) (instOfNatNat (nat_lit 8))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 9) (instOfNatNat (nat_lit 9)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 9) (instOfNatNat (nat_lit 9)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 9) (instOfNatNat (nat_lit 9))) (fun (x_8 : Nat) => motive x_8) (h_9 Unit.unit) m) (fun (x_8 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 9) (instOfNatNat (nat_lit 9))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10))) (fun (x_9 : Nat) => motive x_9) (h_10 Unit.unit) m) (fun (x_9 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 11) (instOfNatNat (nat_lit 11)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 11) (instOfNatNat (nat_lit 11)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 11) (instOfNatNat (nat_lit 11))) (fun (x_10 : Nat) => motive x_10) (h_11 Unit.unit) m) (fun (x_10 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 11) (instOfNatNat (nat_lit 11))))) => @dite.{u_1} (motive m) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12)))) (instDecidableEqNat m (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12)))) (@Eq.ndrec_symm.{u_1, 1} Nat (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12))) (fun (x_11 : Nat) => motive x_11) (h_12 Unit.unit) m) (fun (x_11 : Not (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12))))) => h_13 m))))))))))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.isLeapYear
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (y : Nat), Bool
| ```
| 
| Its value:
| 
| ```lean
| fun (y : Nat) => Bool.and (@BEq.beq.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (@HMod.hMod.{0, 0, 0} Nat Nat Nat (@instHMod.{0} Nat Nat.instMod) y (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4)))) (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))) (Bool.or (@bne.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (@HMod.hMod.{0, 0, 0} Nat Nat Nat (@instHMod.{0} Nat Nat.instMod) y (@OfNat.ofNat.{0} Nat (nat_lit 100) (instOfNatNat (nat_lit 100)))) (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))) (@BEq.beq.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (@HMod.hMod.{0, 0, 0} Nat Nat Nat (@instHMod.{0} Nat Nat.instMod) y (@OfNat.ofNat.{0} Nat (nat_lit 400) (instOfNatNat (nat_lit 400)))) (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset.valid
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| RxDBVerifySpecification.Healthy.IsoOffset → Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (x : RxDBVerifySpecification.Healthy.IsoOffset) => RxDBVerifySpecification.Healthy.IsoOffset.valid.match_1.{1} (fun (x_1 : RxDBVerifySpecification.Healthy.IsoOffset) => Prop) x (fun (upper : Bool) => True) (fun (positive : Bool) => fun (h : Nat) => fun (m : Nat) => And (@LT.lt.{0} Nat instLTNat m (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60)))) (Or (@LT.lt.{0} Nat instLTNat h (@OfNat.ofNat.{0} Nat (nat_lit 14) (instOfNatNat (nat_lit 14)))) (And (@Eq.{1} Nat h (@OfNat.ofNat.{0} Nat (nat_lit 14) (instOfNatNat (nat_lit 14)))) (@Eq.{1} Nat m (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset.valid.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : RxDBVerifySpecification.Healthy.IsoOffset → Sort u_1), ∀ (x : RxDBVerifySpecification.Healthy.IsoOffset), ∀ (h_1 : ∀ (upper : Bool), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc upper)), ∀ (h_2 : ∀ (positive : Bool), ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed positive h m)), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : RxDBVerifySpecification.Healthy.IsoOffset → Sort u_1) => fun (x : RxDBVerifySpecification.Healthy.IsoOffset) => fun (h_1 : ∀ (upper : Bool), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc upper)) => fun (h_2 : ∀ (positive : Bool), ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed positive h m)) => @RxDBVerifySpecification.Healthy.IsoOffset.casesOn.{u_1} (fun (x_1 : RxDBVerifySpecification.Healthy.IsoOffset) => motive x_1) x (fun (upper : Bool) => h_1 upper) (fun (positive : Bool) => fun (hours : Nat) => fun (minutes : Nat) => h_2 positive hours minutes)
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset.casesOn
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {motive : ∀ (t : RxDBVerifySpecification.Healthy.IsoOffset), Sort u}, ∀ (t : RxDBVerifySpecification.Healthy.IsoOffset), ∀ (utc : ∀ (upper : Bool), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc upper)), ∀ (signed : ∀ (positive : Bool), ∀ (hours : Nat), ∀ (minutes : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed positive hours minutes)), motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {motive : ∀ (t : RxDBVerifySpecification.Healthy.IsoOffset), Sort u} => fun (t : RxDBVerifySpecification.Healthy.IsoOffset) => fun (utc : ∀ (upper : Bool), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc upper)) => fun (signed : ∀ (positive : Bool), ∀ (hours : Nat), ∀ (minutes : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed positive hours minutes)) => @RxDBVerifySpecification.Healthy.IsoOffset.rec.{u} motive (fun (upper : Bool) => utc upper) (fun (positive : Bool) => fun (hours : Nat) => fun (minutes : Nat) => signed positive hours minutes) t
| ```
| 
| ### RxDBVerifySpecification.Healthy.daysBeforeYear
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (y : Nat), Nat
| ```
| 
| Its value:
| 
| ```lean
| fun (y : Nat) => have prev : Nat := @HSub.hSub.{0, 0, 0} Nat Nat Nat (@instHSub.{0} Nat instSubNat) y (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))); @HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HSub.hSub.{0, 0, 0} Nat Nat Nat (@instHSub.{0} Nat instSubNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) prev (@OfNat.ofNat.{0} Nat (nat_lit 365) (instOfNatNat (nat_lit 365)))) (@HDiv.hDiv.{0, 0, 0} Nat Nat Nat (@instHDiv.{0} Nat Nat.instDiv) prev (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4))))) (@HDiv.hDiv.{0, 0, 0} Nat Nat Nat (@instHDiv.{0} Nat Nat.instDiv) prev (@OfNat.ofNat.{0} Nat (nat_lit 100) (instOfNatNat (nat_lit 100))))) (@HDiv.hDiv.{0, 0, 0} Nat Nat Nat (@instHDiv.{0} Nat Nat.instDiv) prev (@OfNat.ofNat.{0} Nat (nat_lit 400) (instOfNatNat (nat_lit 400))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.daysBeforeMonth
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (y : Nat), ∀ (m : Nat), Nat
| ```
| 
| Its value:
| 
| ```lean
| fun (y : Nat) => fun (m : Nat) => RxDBVerifySpecification.Healthy.daysInMonth.match_1.{1} (fun (x : Nat) => Nat) m (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0))) (fun («_» : Unit) => @OfNat.ofNat.{0} Nat (nat_lit 31) (instOfNatNat (nat_lit 31))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60))) (@OfNat.ofNat.{0} Nat (nat_lit 59) (instOfNatNat (nat_lit 59)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 91) (instOfNatNat (nat_lit 91))) (@OfNat.ofNat.{0} Nat (nat_lit 90) (instOfNatNat (nat_lit 90)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 121) (instOfNatNat (nat_lit 121))) (@OfNat.ofNat.{0} Nat (nat_lit 120) (instOfNatNat (nat_lit 120)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 152) (instOfNatNat (nat_lit 152))) (@OfNat.ofNat.{0} Nat (nat_lit 151) (instOfNatNat (nat_lit 151)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 182) (instOfNatNat (nat_lit 182))) (@OfNat.ofNat.{0} Nat (nat_lit 181) (instOfNatNat (nat_lit 181)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 213) (instOfNatNat (nat_lit 213))) (@OfNat.ofNat.{0} Nat (nat_lit 212) (instOfNatNat (nat_lit 212)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 244) (instOfNatNat (nat_lit 244))) (@OfNat.ofNat.{0} Nat (nat_lit 243) (instOfNatNat (nat_lit 243)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 274) (instOfNatNat (nat_lit 274))) (@OfNat.ofNat.{0} Nat (nat_lit 273) (instOfNatNat (nat_lit 273)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 305) (instOfNatNat (nat_lit 305))) (@OfNat.ofNat.{0} Nat (nat_lit 304) (instOfNatNat (nat_lit 304)))) (fun («_» : Unit) => @ite.{1} Nat (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.isLeapYear y) Bool.true) (@OfNat.ofNat.{0} Nat (nat_lit 335) (instOfNatNat (nat_lit 335))) (@OfNat.ofNat.{0} Nat (nat_lit 334) (instOfNatNat (nat_lit 334)))) (fun (x : Nat) => @OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset.offsetSeconds
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| RxDBVerifySpecification.Healthy.IsoOffset → Int
| ```
| 
| Its value:
| 
| ```lean
| fun (x : RxDBVerifySpecification.Healthy.IsoOffset) => RxDBVerifySpecification.Healthy.IsoOffset.offsetSeconds.match_1.{1} (fun (x_1 : RxDBVerifySpecification.Healthy.IsoOffset) => Int) x (fun (upper : Bool) => @OfNat.ofNat.{0} Int (nat_lit 0) (@instOfNat (nat_lit 0))) (fun (h : Nat) => fun (m : Nat) => Int.ofNat (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) h (@OfNat.ofNat.{0} Nat (nat_lit 3600) (instOfNatNat (nat_lit 3600)))) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) m (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60)))))) (fun (h : Nat) => fun (m : Nat) => @Neg.neg.{0} Int Int.instNegInt (Int.ofNat (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) h (@OfNat.ofNat.{0} Nat (nat_lit 3600) (instOfNatNat (nat_lit 3600)))) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) m (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60)))))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset.offsetSeconds.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : RxDBVerifySpecification.Healthy.IsoOffset → Sort u_1), ∀ (x : RxDBVerifySpecification.Healthy.IsoOffset), ∀ (h_1 : ∀ (upper : Bool), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc upper)), ∀ (h_2 : ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed Bool.true h m)), ∀ (h_3 : ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed Bool.false h m)), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : RxDBVerifySpecification.Healthy.IsoOffset → Sort u_1) => fun (x : RxDBVerifySpecification.Healthy.IsoOffset) => fun (h_1 : ∀ (upper : Bool), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc upper)) => fun (h_2 : ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed Bool.true h m)) => fun (h_3 : ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed Bool.false h m)) => @RxDBVerifySpecification.Healthy.IsoOffset.casesOn.{u_1} (fun (x_1 : RxDBVerifySpecification.Healthy.IsoOffset) => motive x_1) x (fun (upper : Bool) => h_1 upper) (fun (positive : Bool) => fun (hours : Nat) => fun (minutes : Nat) => @Bool.casesOn.{u_1} (fun (x_1 : Bool) => motive (RxDBVerifySpecification.Healthy.IsoOffset.signed x_1 hours minutes)) positive (h_3 hours minutes) (h_2 hours minutes))
| ```
| 
| ### RxDBVerifySpecification.Healthy.maxUtcSeconds
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| Nat
| ```
| 
| Its value:
| 
| ```lean
| @OfNat.ofNat.{0} Nat (nat_lit 315537897599) (instOfNatNat (nat_lit 315537897599))
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.format
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (inst : RxDBVerifySpecification.Healthy.CalendarInstant), String
| ```
| 
| Its value:
| 
| ```lean
| fun (inst : RxDBVerifySpecification.Healthy.CalendarInstant) => String.ofList (RxDBVerifySpecification.Healthy.CalendarInstant.formatChars inst)
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.formatChars
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (inst : RxDBVerifySpecification.Healthy.CalendarInstant), List.{0} Char
| ```
| 
| Its value:
| 
| ```lean
| fun (inst : RxDBVerifySpecification.Healthy.CalendarInstant) => have fracPart : List.{0} Char := RxDBVerifySpecification.Healthy.CalendarInstant.formatChars.match_1.{1} (fun (x : List.{0} Nat) => List.{0} Char) (RxDBVerifySpecification.Healthy.CalendarInstant.fracDigits inst) (fun («_» : Unit) => @List.nil.{0} Char) (fun (ds : List.{0} Nat) => @List.cons.{0} Char (Char.ofNat (nat_lit 46)) (@List.map.{0, 0} Nat Char RxDBVerifySpecification.Healthy.digitChar ds)); @HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 4) (instOfNatNat (nat_lit 4))) (RxDBVerifySpecification.Healthy.CalendarInstant.year inst)) (@List.cons.{0} Char (Char.ofNat (nat_lit 45)) (@List.nil.{0} Char))) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) (RxDBVerifySpecification.Healthy.CalendarInstant.month inst))) (@List.cons.{0} Char (Char.ofNat (nat_lit 45)) (@List.nil.{0} Char))) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) (RxDBVerifySpecification.Healthy.CalendarInstant.day inst))) (@List.cons.{0} Char (@ite.{1} Char (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.CalendarInstant.upperT inst) Bool.true) (instDecidableEqBool (RxDBVerifySpecification.Healthy.CalendarInstant.upperT inst) Bool.true) (Char.ofNat (nat_lit 84)) (Char.ofNat (nat_lit 116))) (@List.nil.{0} Char))) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) (RxDBVerifySpecification.Healthy.CalendarInstant.hour inst))) (@List.cons.{0} Char (Char.ofNat (nat_lit 58)) (@List.nil.{0} Char))) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) (RxDBVerifySpecification.Healthy.CalendarInstant.minute inst))) (@List.cons.{0} Char (Char.ofNat (nat_lit 58)) (@List.nil.{0} Char))) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) (RxDBVerifySpecification.Healthy.CalendarInstant.second inst))) fracPart) (RxDBVerifySpecification.Healthy.IsoOffset.formatChars (RxDBVerifySpecification.Healthy.CalendarInstant.offset inst))
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.formatChars.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : List.{0} Nat → Sort u_1), ∀ (x : List.{0} Nat), ∀ (h_1 : ∀ («_» : Unit), motive (@List.nil.{0} Nat)), ∀ (h_2 : ∀ (ds : List.{0} Nat), motive ds), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : List.{0} Nat → Sort u_1) => fun (x : List.{0} Nat) => fun (h_1 : ∀ («_» : Unit), motive (@List.nil.{0} Nat)) => fun (h_2 : ∀ (ds : List.{0} Nat), motive ds) => @RxDBVerifySpecification.Healthy.CalendarInstant.formatChars._sparseCasesOn_1.{u_1, 0} Nat (fun (x_1 : List.{0} Nat) => motive x_1) x (h_1 Unit.unit) (fun (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{0} Nat x)) => h_2 x)
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.formatChars._sparseCasesOn_1
| 
| A definition. It has the universe parameters u_1, u, in that order. Its type:
| 
| ```lean
| ∀ {α : Type u}, ∀ {motive : ∀ (t : List.{u} α), Sort u_1}, ∀ (t : List.{u} α), ∀ (nil : motive (@List.nil.{u} α)), (∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α t)), motive t) → motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {α : Type u} => fun {motive : ∀ (t : List.{u} α), Sort u_1} => fun (t : List.{u} α) => fun (nil : motive (@List.nil.{u} α)) => @List.rec.{u_1, u} α (fun (x : List.{u} α) => (∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α x)), motive x) → motive x) (fun («else» : ∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α (@List.nil.{u} α))), motive (@List.nil.{u} α)) => nil) (fun (head : α) => fun (tail : List.{u} α) => fun (tail_ih : (∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α tail)), motive tail) → motive tail) => fun («else» : ∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α (@List.cons.{u} α head tail))), motive (@List.cons.{u} α head tail)) => «else» (@Nat.ne_of_beq_eq_false (Nat.land (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) (Nat.shiftRight (nat_lit 1) (nat_lit 1))) (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) (@Eq.refl.{1} Bool Bool.false))) t
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.fracDigits
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 8, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), List.{0} Nat
| ```
| 
| ### RxDBVerifySpecification.Healthy.digitChar
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (d : Nat), Char
| ```
| 
| Its value:
| 
| ```lean
| fun (d : Nat) => Char.ofNat (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (Char.toNat (Char.ofNat (nat_lit 48))) d)
| ```
| 
| ### RxDBVerifySpecification.Healthy.formatFixedDigits
| 
| A definition by structural recursion. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (width : Nat), ∀ (value : Nat), List.{0} Char
| ```
| 
| Its value is not printed: Lean compiles a definition by recursion into a term its syntax cannot write. In its place is the equation Lean proves for it, `RxDBVerifySpecification.Healthy.formatFixedDigits.eq_def`, which Lean's kernel checked, stating its value at every argument:
| 
| ```lean
| ∀ (width : Nat), ∀ (value : Nat), @Eq.{1} (List.{0} Char) (RxDBVerifySpecification.Healthy.formatFixedDigits width value) (RxDBVerifySpecification.Healthy.formatFixedDigits.match_1.{1} (fun (x : Nat) => List.{0} Char) width (fun («_» : Unit) => @List.nil.{0} Char) (fun (w : Nat) => @HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (RxDBVerifySpecification.Healthy.formatFixedDigits w (@HDiv.hDiv.{0, 0, 0} Nat Nat Nat (@instHDiv.{0} Nat Nat.instDiv) value (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10))))) (@List.cons.{0} Char (RxDBVerifySpecification.Healthy.digitChar (@HMod.hMod.{0, 0, 0} Nat Nat Nat (@instHMod.{0} Nat Nat.instMod) value (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10))))) (@List.nil.{0} Char))))
| ```
| 
| The equation determines RxDBVerifySpecification.Healthy.formatFixedDigits: Lean accepts a definition by structural recursion only when the right of the equation uses the values of RxDBVerifySpecification.Healthy.formatFixedDigits, and of any function defined together with it, only at structural subterms of the arguments it recurses on, so only one function, or family of functions defined together, satisfies their equations. RxDBVerifySpecification.Healthy.formatFixedDigits and its equation rest on no axiom but Lean's own.
| 
| ### RxDBVerifySpecification.Healthy.formatFixedDigits.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : Nat → Sort u_1), ∀ (width : Nat), ∀ (h_1 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))), ∀ (h_2 : ∀ (w : Nat), motive (Nat.succ w)), motive width
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : Nat → Sort u_1) => fun (width : Nat) => fun (h_1 : ∀ («_» : Unit), motive (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))) => fun (h_2 : ∀ (w : Nat), motive (Nat.succ w)) => @Nat.casesOn.{u_1} (fun (x : Nat) => motive x) width (h_1 Unit.unit) (fun (n : Nat) => h_2 n)
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.year
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 1, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.month
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 2, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.day
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 3, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.upperT
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 4, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), Bool
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.hour
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 5, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.minute
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 6, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.second
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 7, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset.formatChars
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| RxDBVerifySpecification.Healthy.IsoOffset → List.{0} Char
| ```
| 
| Its value:
| 
| ```lean
| fun (x : RxDBVerifySpecification.Healthy.IsoOffset) => RxDBVerifySpecification.Healthy.IsoOffset.formatChars.match_1.{1} (fun (x_1 : RxDBVerifySpecification.Healthy.IsoOffset) => List.{0} Char) x (fun («_» : Unit) => @List.cons.{0} Char (Char.ofNat (nat_lit 90)) (@List.nil.{0} Char)) (fun («_» : Unit) => @List.cons.{0} Char (Char.ofNat (nat_lit 122)) (@List.nil.{0} Char)) (fun (positive : Bool) => fun (h : Nat) => fun (m : Nat) => @List.cons.{0} Char (@ite.{1} Char (@Eq.{1} Bool positive Bool.true) (instDecidableEqBool positive Bool.true) (Char.ofNat (nat_lit 43)) (Char.ofNat (nat_lit 45))) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) h) (@List.cons.{0} Char (Char.ofNat (nat_lit 58)) (RxDBVerifySpecification.Healthy.formatFixedDigits (@OfNat.ofNat.{0} Nat (nat_lit 2) (instOfNatNat (nat_lit 2))) m))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.IsoOffset.formatChars.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : RxDBVerifySpecification.Healthy.IsoOffset → Sort u_1), ∀ (x : RxDBVerifySpecification.Healthy.IsoOffset), ∀ (h_1 : ∀ («_» : Unit), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc Bool.true)), ∀ (h_2 : ∀ («_» : Unit), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc Bool.false)), ∀ (h_3 : ∀ (positive : Bool), ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed positive h m)), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : RxDBVerifySpecification.Healthy.IsoOffset → Sort u_1) => fun (x : RxDBVerifySpecification.Healthy.IsoOffset) => fun (h_1 : ∀ («_» : Unit), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc Bool.true)) => fun (h_2 : ∀ («_» : Unit), motive (RxDBVerifySpecification.Healthy.IsoOffset.utc Bool.false)) => fun (h_3 : ∀ (positive : Bool), ∀ (h : Nat), ∀ (m : Nat), motive (RxDBVerifySpecification.Healthy.IsoOffset.signed positive h m)) => @RxDBVerifySpecification.Healthy.IsoOffset.casesOn.{u_1} (fun (x_1 : RxDBVerifySpecification.Healthy.IsoOffset) => motive x_1) x (fun (upper : Bool) => @Bool.casesOn.{u_1} (fun (x_1 : Bool) => motive (RxDBVerifySpecification.Healthy.IsoOffset.utc x_1)) upper (h_2 Unit.unit) (h_1 Unit.unit)) (fun (positive : Bool) => fun (hours : Nat) => fun (minutes : Nat) => h_3 positive hours minutes)
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.offset
| 
| A function that reads a field of a structure: its value is `fun` over its first 1 arguments and returns field number 9, counted after the parameters in the type of RxDBVerifySpecification.Healthy.CalendarInstant's constructor, of its argument number 1, a value of RxDBVerifySpecification.Healthy.CalendarInstant. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (self : RxDBVerifySpecification.Healthy.CalendarInstant), RxDBVerifySpecification.Healthy.IsoOffset
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.utcTicks
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (inst : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| Its value:
| 
| ```lean
| fun (inst : RxDBVerifySpecification.Healthy.CalendarInstant) => @HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) (RxDBVerifySpecification.Healthy.CalendarInstant.utcSeconds inst) (@OfNat.ofNat.{0} Nat (nat_lit 10000000) (instOfNatNat (nat_lit 10000000)))) (RxDBVerifySpecification.Healthy.fracDigitsToTicks (RxDBVerifySpecification.Healthy.CalendarInstant.fracDigits inst))
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.utcSeconds
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (inst : RxDBVerifySpecification.Healthy.CalendarInstant), Nat
| ```
| 
| Its value:
| 
| ```lean
| fun (inst : RxDBVerifySpecification.Healthy.CalendarInstant) => have localSec : Int := Int.ofNat (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (RxDBVerifySpecification.Healthy.daysBeforeYear (RxDBVerifySpecification.Healthy.CalendarInstant.year inst)) (RxDBVerifySpecification.Healthy.daysBeforeMonth (RxDBVerifySpecification.Healthy.CalendarInstant.year inst) (RxDBVerifySpecification.Healthy.CalendarInstant.month inst))) (@HSub.hSub.{0, 0, 0} Nat Nat Nat (@instHSub.{0} Nat instSubNat) (RxDBVerifySpecification.Healthy.CalendarInstant.day inst) (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))))) (@OfNat.ofNat.{0} Nat (nat_lit 86400) (instOfNatNat (nat_lit 86400)))) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) (RxDBVerifySpecification.Healthy.CalendarInstant.hour inst) (@OfNat.ofNat.{0} Nat (nat_lit 3600) (instOfNatNat (nat_lit 3600))))) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) (RxDBVerifySpecification.Healthy.CalendarInstant.minute inst) (@OfNat.ofNat.{0} Nat (nat_lit 60) (instOfNatNat (nat_lit 60))))) (RxDBVerifySpecification.Healthy.CalendarInstant.second inst)); Int.toNat (@HSub.hSub.{0, 0, 0} Int Int Int (@instHSub.{0} Int Int.instSub) localSec (RxDBVerifySpecification.Healthy.IsoOffset.offsetSeconds (RxDBVerifySpecification.Healthy.CalendarInstant.offset inst)))
| ```
| 
| ### RxDBVerifySpecification.Healthy.fracDigitsToTicks
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (ds : List.{0} Nat), Nat
| ```
| 
| Its value:
| 
| ```lean
| fun (ds : List.{0} Nat) => RxDBVerifySpecification.Healthy.fracTicksGo (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0))) (@OfNat.ofNat.{0} Nat (nat_lit 7) (instOfNatNat (nat_lit 7))) ds
| ```
| 
| ### RxDBVerifySpecification.Healthy.fracTicksGo
| 
| A definition by structural recursion. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (acc : Nat), ∀ (rem : Nat), List.{0} Nat → Nat
| ```
| 
| Its value is not printed: Lean compiles a definition by recursion into a term its syntax cannot write. In its place is the equation Lean proves for it, `RxDBVerifySpecification.Healthy.fracTicksGo.eq_def`, which Lean's kernel checked, stating its value at every argument:
| 
| ```lean
| ∀ (acc : Nat), ∀ (rem : Nat), ∀ (x : List.{0} Nat), @Eq.{1} Nat (RxDBVerifySpecification.Healthy.fracTicksGo acc rem x) (RxDBVerifySpecification.Healthy.fracTicksGo.match_1.{1} (fun (x_1 : List.{0} Nat) => Nat) x (fun («_» : Unit) => @HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) acc (@HPow.hPow.{0, 0, 0} Nat Nat Nat (@instHPow.{0, 0} Nat Nat (@instPowNat.{0} Nat instNatPowNat)) (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10))) rem)) (fun (d : Nat) => fun (ds : List.{0} Nat) => RxDBVerifySpecification.Healthy.formatFixedDigits.match_1.{1} (fun (x_1 : Nat) => Nat) rem (fun («_» : Unit) => acc) (fun (r : Nat) => RxDBVerifySpecification.Healthy.fracTicksGo (@HAdd.hAdd.{0, 0, 0} Nat Nat Nat (@instHAdd.{0} Nat instAddNat) (@HMul.hMul.{0, 0, 0} Nat Nat Nat (@instHMul.{0} Nat instMulNat) acc (@OfNat.ofNat.{0} Nat (nat_lit 10) (instOfNatNat (nat_lit 10)))) d) r ds)))
| ```
| 
| The equation determines RxDBVerifySpecification.Healthy.fracTicksGo: Lean accepts a definition by structural recursion only when the right of the equation uses the values of RxDBVerifySpecification.Healthy.fracTicksGo, and of any function defined together with it, only at structural subterms of the arguments it recurses on, so only one function, or family of functions defined together, satisfies their equations. RxDBVerifySpecification.Healthy.fracTicksGo and its equation rest on no axiom but Lean's own.
| 
| ### RxDBVerifySpecification.Healthy.fracTicksGo.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : List.{0} Nat → Sort u_1), ∀ (x : List.{0} Nat), ∀ (h_1 : ∀ («_» : Unit), motive (@List.nil.{0} Nat)), ∀ (h_2 : ∀ (d : Nat), ∀ (ds : List.{0} Nat), motive (@List.cons.{0} Nat d ds)), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : List.{0} Nat → Sort u_1) => fun (x : List.{0} Nat) => fun (h_1 : ∀ («_» : Unit), motive (@List.nil.{0} Nat)) => fun (h_2 : ∀ (d : Nat), ∀ (ds : List.{0} Nat), motive (@List.cons.{0} Nat d ds)) => @List.casesOn.{u_1, 0} Nat (fun (x_1 : List.{0} Nat) => motive x_1) x (h_1 Unit.unit) (fun (head : Nat) => fun (tail : List.{0} Nat) => h_2 head tail)
| ```
| 
| ### RxDBVerifySpecification.Healthy.HealthyIso8601
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (s : String), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (s : String) => @Exists.{1} RxDBVerifySpecification.Healthy.CalendarInstant (fun (inst : RxDBVerifySpecification.Healthy.CalendarInstant) => @Eq.{1} String (RxDBVerifySpecification.Healthy.CalendarInstant.format inst) s)
| ```
| 
| ### LeanIntent.IntentRecord.Meets
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => And (@LeanIntent.IntentRecord.Dom.{u} W r w) (@LeanIntent.IntentRecord.Props.{u} W r w)
| ```
| 
| ### LeanIntent.IntentRecord
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.IntentRecord.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (shape : LeanIntent.Shape.{u} W), ∀ (dom : List.{u} (LeanIntent.Clause.{u} W)), ∀ (props : List.{u} (LeanIntent.Clause.{u} W)), ∀ (vocab : List.{u + 1} LeanIntent.Pred.{u}), LeanIntent.IntentRecord.{u} W
| ```
| 
| ### LeanIntent.Clause
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Clause.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (holds : W → Prop), LeanIntent.Clause.{u} W
| ```
| 
| ### LeanIntent.Pred
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Pred.mk
| 
| ```lean
| ∀ (name : String), ∀ (Arg : Type u), ∀ (holds : Arg → Prop), LeanIntent.Pred.{u}
| ```
| 
| ### LeanIntent.IntentRecord.Dom
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (d : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.dom.{u} W r) d → @LeanIntent.Clause.holds.{u} W d w
| ```
| 
| ### LeanIntent.IntentRecord.dom
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Clause.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Clause's constructor, of its argument number 2, a value of LeanIntent.Clause. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Clause.{u} W), W → Prop
| ```
| 
| ### LeanIntent.IntentRecord.Props
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (p : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.props.{u} W r) p → @LeanIntent.Clause.holds.{u} W p w
| ```
| 
| ### LeanIntent.IntentRecord.props
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Consequence.HoldsOf
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (c : LeanIntent.Consequence.{u} W), ∀ (r : LeanIntent.IntentRecord.{u} W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (c : LeanIntent.Consequence.{u} W) => fun (r : LeanIntent.IntentRecord.{u} W) => LeanIntent.Consequence.HoldsOf.match_1.{1} (fun (x : LeanIntent.Consequence.Kind) => Prop) (@LeanIntent.Consequence.kind.{u} W c) (fun («_» : Unit) => ∀ (w : W), @LeanIntent.IntentRecord.Meets.{u} W r w → @LeanIntent.Consequence.holds.{u} W c w) (fun («_» : Unit) => @LeanIntent.HasInstance.{u + 1} W (fun (w : W) => And (@LeanIntent.IntentRecord.Meets.{u} W r w) (@LeanIntent.Consequence.holds.{u} W c w)))
| ```
| 
| ### LeanIntent.Consequence
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (kind : LeanIntent.Consequence.Kind), ∀ (holds : W → Prop), LeanIntent.Consequence.{u} W
| ```
| 
| ### LeanIntent.Consequence.Kind
| 
| An inductive type. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.Kind.entailment
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| #### LeanIntent.Consequence.Kind.possibility
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.HoldsOf.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : LeanIntent.Consequence.Kind → Sort u_1), ∀ (x : LeanIntent.Consequence.Kind), ∀ (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment), ∀ (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : LeanIntent.Consequence.Kind → Sort u_1) => fun (x : LeanIntent.Consequence.Kind) => fun (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment) => fun (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.casesOn.{u_1} (fun (x_1 : LeanIntent.Consequence.Kind) => motive x_1) x (h_1 Unit.unit) (h_2 Unit.unit)
| ```
| 
| ### LeanIntent.Consequence.Kind.casesOn
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u}, ∀ (t : LeanIntent.Consequence.Kind), ∀ (entailment : motive LeanIntent.Consequence.Kind.entailment), ∀ (possibility : motive LeanIntent.Consequence.Kind.possibility), motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u} => fun (t : LeanIntent.Consequence.Kind) => fun (entailment : motive LeanIntent.Consequence.Kind.entailment) => fun (possibility : motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.rec.{u} motive entailment possibility t
| ```
| 
| ### LeanIntent.Consequence.kind
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), W → Prop
| ```
| 
| ### LeanIntent.HasInstance
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ {α : Sort u_1}, ∀ (P : α → Prop), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {α : Sort u_1} => fun (P : α → Prop) => @Exists.{u_1} α (fun (a : α) => P a)
| ```
| 
| ## Lean's own libraries
| 
| The declarations of Lean's own libraries (Init, Std, Lean and Lake) are not printed: they are those of Lean 4.36.0, commit 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9, which made this text. A declaration is counted as Lean's own when Lean found the module that declares it in that release's library directory.
| 
consequence accepts_lowercase_t_separator
shown as entailment
predicate 376
| # A consequence's predicate
| 
| Printed exactly: as Lean syntax that Lean elaborates back to the term its kernel checks, binder names and metadata aside, from the root namespace with nothing opened.
| 
| ```lean
| fun (f : String → Option.{0} Nat) => @Eq.{1} (Option.{0} Nat) (f "2026-01-01t00:00:00Z") (@Option.some.{0} Nat (@OfNat.ofNat.{0} Nat (nat_lit 639028224000000000) (instOfNatNat (nat_lit 639028224000000000))))
| ```
| 
| ## Definitions the predicate reaches
| 
| Each is printed in full, as in the rendering of a record, with what an answer to it asks of every later revision (`LeanIntent.Answer.KeptBy`).
| 
| ### LeanIntent.Answer.KeptBy
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (a : LeanIntent.Answer.{u} W), ∀ (r : LeanIntent.IntentRecord.{u} W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (a : LeanIntent.Answer.{u} W) => fun (r : LeanIntent.IntentRecord.{u} W) => LeanIntent.Answer.KeptBy.match_1.{1} (fun (x : LeanIntent.Consequence.Kind) => fun (x_1 : LeanIntent.Verdict) => Prop) (@LeanIntent.Consequence.kind.{u} W (@LeanIntent.Answer.consequence.{u} W a)) (@LeanIntent.Answer.verdict.{u} W a) (fun («_» : Unit) => ∀ (w : W), @LeanIntent.IntentRecord.Meets.{u} W r w → @LeanIntent.Consequence.holds.{u} W (@LeanIntent.Answer.consequence.{u} W a) w) (fun («_» : Unit) => @LeanIntent.HasInstance.{u + 1} W (fun (w : W) => And (@LeanIntent.IntentRecord.Meets.{u} W r w) (Not (@LeanIntent.Consequence.holds.{u} W (@LeanIntent.Answer.consequence.{u} W a) w)))) (fun («_» : Unit) => @LeanIntent.HasInstance.{u + 1} W (fun (w : W) => And (@LeanIntent.IntentRecord.Meets.{u} W r w) (@LeanIntent.Consequence.holds.{u} W (@LeanIntent.Answer.consequence.{u} W a) w))) (fun («_» : Unit) => ∀ (w : W), @LeanIntent.IntentRecord.Meets.{u} W r w → Not (@LeanIntent.Consequence.holds.{u} W (@LeanIntent.Answer.consequence.{u} W a) w))
| ```
| 
| ### LeanIntent.Answer
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Answer.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (consequence : LeanIntent.Consequence.{u} W), ∀ (verdict : LeanIntent.Verdict), LeanIntent.Answer.{u} W
| ```
| 
| ### LeanIntent.Consequence
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (kind : LeanIntent.Consequence.Kind), ∀ (holds : W → Prop), LeanIntent.Consequence.{u} W
| ```
| 
| ### LeanIntent.Consequence.Kind
| 
| An inductive type. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.Kind.entailment
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| #### LeanIntent.Consequence.Kind.possibility
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Verdict
| 
| An inductive type. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Verdict.confirmed
| 
| ```lean
| LeanIntent.Verdict
| ```
| 
| #### LeanIntent.Verdict.declined
| 
| ```lean
| LeanIntent.Verdict
| ```
| 
| ### LeanIntent.IntentRecord
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.IntentRecord.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (shape : LeanIntent.Shape.{u} W), ∀ (dom : List.{u} (LeanIntent.Clause.{u} W)), ∀ (props : List.{u} (LeanIntent.Clause.{u} W)), ∀ (vocab : List.{u + 1} LeanIntent.Pred.{u}), LeanIntent.IntentRecord.{u} W
| ```
| 
| ### LeanIntent.Shape
| 
| An inductive type. It has the universe parameter u. Its type:
| 
| ```lean
| Type u → Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 1 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Shape.value
| 
| ```lean
| ∀ (W : Type u), LeanIntent.Shape.{u} W
| ```
| 
| #### LeanIntent.Shape.function
| 
| ```lean
| ∀ (A : Type u), ∀ (B : A → Type u), LeanIntent.Shape.{u} (∀ (x : A), B x)
| ```
| 
| #### LeanIntent.Shape.step
| 
| ```lean
| ∀ (S : Type u), LeanIntent.Shape.{u} (S → S)
| ```
| 
| #### LeanIntent.Shape.stepOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), LeanIntent.Shape.{u} (S → I → S)
| ```
| 
| #### LeanIntent.Shape.action
| 
| ```lean
| ∀ (S : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.actionOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → I → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.bundle
| 
| ```lean
| ∀ {W : Type u}, ∀ {D : Type u}, ∀ (data : W → D), ∀ (first : LeanIntent.Member.{u} W), ∀ (rest : List.{u + 1} (LeanIntent.Member.{u} W)), LeanIntent.Shape.{u} W
| ```
| 
| ### LeanIntent.Member
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Member.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (In : Type u), ∀ (Out : Type u), ∀ (get : W → In → Out), LeanIntent.Member.{u} W
| ```
| 
| ### LeanIntent.Clause
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Clause.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (holds : W → Prop), LeanIntent.Clause.{u} W
| ```
| 
| ### LeanIntent.Pred
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Pred.mk
| 
| ```lean
| ∀ (name : String), ∀ (Arg : Type u), ∀ (holds : Arg → Prop), LeanIntent.Pred.{u}
| ```
| 
| ### LeanIntent.Answer.KeptBy.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : LeanIntent.Consequence.Kind → LeanIntent.Verdict → Sort u_1), ∀ (x : LeanIntent.Consequence.Kind), ∀ (x_1 : LeanIntent.Verdict), ∀ (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment LeanIntent.Verdict.confirmed), ∀ (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment LeanIntent.Verdict.declined), ∀ (h_3 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility LeanIntent.Verdict.confirmed), ∀ (h_4 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility LeanIntent.Verdict.declined), motive x x_1
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : LeanIntent.Consequence.Kind → LeanIntent.Verdict → Sort u_1) => fun (x : LeanIntent.Consequence.Kind) => fun (x_1 : LeanIntent.Verdict) => fun (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment LeanIntent.Verdict.confirmed) => fun (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment LeanIntent.Verdict.declined) => fun (h_3 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility LeanIntent.Verdict.confirmed) => fun (h_4 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility LeanIntent.Verdict.declined) => @LeanIntent.Consequence.Kind.casesOn.{u_1} (fun (x_2 : LeanIntent.Consequence.Kind) => motive x_2 x_1) x (@LeanIntent.Verdict.casesOn.{u_1} (fun (x_2 : LeanIntent.Verdict) => motive LeanIntent.Consequence.Kind.entailment x_2) x_1 (h_1 Unit.unit) (h_2 Unit.unit)) (@LeanIntent.Verdict.casesOn.{u_1} (fun (x_2 : LeanIntent.Verdict) => motive LeanIntent.Consequence.Kind.possibility x_2) x_1 (h_3 Unit.unit) (h_4 Unit.unit))
| ```
| 
| ### LeanIntent.Consequence.Kind.casesOn
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u}, ∀ (t : LeanIntent.Consequence.Kind), ∀ (entailment : motive LeanIntent.Consequence.Kind.entailment), ∀ (possibility : motive LeanIntent.Consequence.Kind.possibility), motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u} => fun (t : LeanIntent.Consequence.Kind) => fun (entailment : motive LeanIntent.Consequence.Kind.entailment) => fun (possibility : motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.rec.{u} motive entailment possibility t
| ```
| 
| ### LeanIntent.Verdict.casesOn
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {motive : ∀ (t : LeanIntent.Verdict), Sort u}, ∀ (t : LeanIntent.Verdict), ∀ (confirmed : motive LeanIntent.Verdict.confirmed), ∀ (declined : motive LeanIntent.Verdict.declined), motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {motive : ∀ (t : LeanIntent.Verdict), Sort u} => fun (t : LeanIntent.Verdict) => fun (confirmed : motive LeanIntent.Verdict.confirmed) => fun (declined : motive LeanIntent.Verdict.declined) => @LeanIntent.Verdict.rec.{u} motive confirmed declined t
| ```
| 
| ### LeanIntent.Consequence.kind
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Answer.consequence
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 1, counted after the parameters in the type of LeanIntent.Answer's constructor, of its argument number 2, a value of LeanIntent.Answer. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Answer.{u} W), LeanIntent.Consequence.{u} W
| ```
| 
| ### LeanIntent.Answer.verdict
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Answer's constructor, of its argument number 2, a value of LeanIntent.Answer. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Answer.{u} W), LeanIntent.Verdict
| ```
| 
| ### LeanIntent.IntentRecord.Meets
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => And (@LeanIntent.IntentRecord.Dom.{u} W r w) (@LeanIntent.IntentRecord.Props.{u} W r w)
| ```
| 
| ### LeanIntent.IntentRecord.Dom
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (d : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.dom.{u} W r) d → @LeanIntent.Clause.holds.{u} W d w
| ```
| 
| ### LeanIntent.IntentRecord.dom
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Clause.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Clause's constructor, of its argument number 2, a value of LeanIntent.Clause. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Clause.{u} W), W → Prop
| ```
| 
| ### LeanIntent.IntentRecord.Props
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (p : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.props.{u} W r) p → @LeanIntent.Clause.holds.{u} W p w
| ```
| 
| ### LeanIntent.IntentRecord.props
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Consequence.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), W → Prop
| ```
| 
| ### LeanIntent.HasInstance
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ {α : Sort u_1}, ∀ (P : α → Prop), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {α : Sort u_1} => fun (P : α → Prop) => @Exists.{u_1} α (fun (a : α) => P a)
| ```
| 
| ## Lean's own libraries
| 
| The declarations of Lean's own libraries (Init, Std, Lean and Lake) are not printed: they are those of Lean 4.36.0, commit 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9, which made this text. A declaration is counted as Lean's own when Lean found the module that declares it in that release's library directory.
| 
verdict confirmed
"##

@[expose] def cliPathRestatementAnswer : String := r##"lean-intent statement 1
kind answer
project rxdb-verify
id confirm-clipath-restatement-1
date 2026-12-15
words 1
| proceed per your recommendations. and yes i confirm.
by richard
as owner
record RxDBVerifySpecification.Records.cliPathRecord
revision 485
| # The intent record RxDBVerifySpecification.Records.cliPathRecord
| 
| Each statement is printed exactly: as Lean syntax that Lean elaborates back to the term its kernel checks, binder names and metadata aside, from the root namespace with nothing opened. The plain words after it are written by a model and are trusted, not proved.
| 
| ## Shape
| 
| ### The subject
| 
| ```lean
| LeanIntent.Shape.function.{0} Bool (fun (a : Bool) => String → Bool)
| ```
| 
| - **Requires:** A pure total boolean validator mapping allowTrailing : Bool and path : String to Bool.
| - **Rules out:** Partial, IO-dependent, or non-function subjects.
| - **Still allows:** Any total function of type Bool → String → Bool satisfying CliPathSpec.
| - **Freedom O5 leaves:** Unique function up to extensional equality (O5 .eq).
| 
| ## Domain hypotheses
| 
| None.
| 
| ## Properties
| 
| ### accepts a CLI or environment path iff it is canonical with no traversal, control chars, or backslashes
| 
| ```lean
| fun (f : Bool → String → Bool) => ∀ (allowTrailing : Bool), ∀ (s : String), RxDBVerifySpecification.Spec.CliPathSpec allowTrailing s (f allowTrailing s)
| ```
| 
| - **Requires:** For every boolean allowTrailing and every string s, f allowTrailing s = true iff HealthyCliPath allowTrailing s holds: s decomposes into an optional leading '/', one or more non-empty slash-separated segments (none equal to '.' or '..', none containing '/', '\\', or ASCII control chars < 32 or 127), and an optional trailing '/' permitted only when allowTrailing = true, with no leading or trailing ASCII whitespace.
| - **Rules out:** Empty strings, '.', '..' segments, empty segments ('//'), backslashes, ASCII control chars, leading/trailing ASCII whitespace, disallowed trailing '/', bare '/', or refusing any healthy path.
| - **Still allows:** Only the unique total function matching HealthyCliPath at every (allowTrailing, s).
| - **Freedom O5 leaves:** None: two functions meeting this record are extensionally equal (O5 .eq).
| 
| ## Vocabulary
| 
| ### CliPathSpec, a predicate over `Prod.{0, 0} Bool (Prod.{0, 0} String Bool)`
| 
| ```lean
| fun (p : Prod.{0, 0} Bool (Prod.{0, 0} String Bool)) => RxDBVerifySpecification.Spec.CliPathSpec (@Prod.fst.{0, 0} Bool (Prod.{0, 0} String Bool) p) (@Prod.fst.{0, 0} String Bool (@Prod.snd.{0, 0} Bool (Prod.{0, 0} String Bool) p)) (@Prod.snd.{0, 0} String Bool (@Prod.snd.{0, 0} Bool (Prod.{0, 0} String Bool) p))
| ```
| 
| - **Requires:** CliPathSpec allowTrailing s ok holds iff ok = true ↔ HealthyCliPath allowTrailing s.
| - **Rules out:** Disagreement with HealthyCliPath on any input pair.
| - **Still allows:** Exact boolean decision of HealthyCliPath.
| - **Freedom O5 leaves:** Uniquely determines ok for every (allowTrailing, s).
| 
| ## Consequences
| 
| ### rejects_bare_root_slash, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : Bool → String → Bool) => @Eq.{1} Bool (f Bool.true "/") Bool.false
| ```
| 
| - **Requires:** Every function meeting cliPathRecord rejects bare root path "/" even when allowTrailing = true (because HealthyCliPath requires segs ≠ []).
| - **Rules out:** Validators accepting bare "/" when allowTrailing = true (the Step 3 blind reading).
| - **Still allows:** Fail-closed rejection of root directory "/" as a CLI trace or directory argument.
| - **Freedom O5 leaves:** Fork for owner decision: keep bare "/" rejected fail-closed or accept "/" when allowTrailing = true.
| 
| ### refusal_only_on_unhealthy_path, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : Bool → String → Bool) => ∀ (allowTrailing : Bool), ∀ (s : String), @Eq.{1} Bool (f allowTrailing s) Bool.false → Not (RxDBVerifySpecification.Healthy.HealthyCliPath allowTrailing s)
| ```
| 
| - **Requires:** For every allowTrailing and s, whenever a function meeting the record returns false, HealthyCliPath allowTrailing s does not hold.
| - **Rules out:** Extra refusals on canonical healthy paths or always-false validators.
| - **Still allows:** Refusal strictly on non-canonical or unsafe path inputs.
| - **Freedom O5 leaves:** Unhealthy paths always return false.
| 
| ## Definitions the record's meaning reaches
| 
| These are not statements of the record: each is a declaration that a statement above depends on, or that says what it is for a subject to meet the record and for a consequence to hold of it as shown, with everything those depend on in turn. Each is printed in full: its type, a definition's value, or for a definition by structural or well-founded recursion the equation that determines it, and an inductive type's constructors, which for a structure are its fields; a theorem's proof and an opaque constant's value are not, since no term that uses them depends on more than their types. Their plain words are those of the statements that use them.
| 
| ### LeanIntent.Shape
| 
| An inductive type. It has the universe parameter u. Its type:
| 
| ```lean
| Type u → Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 1 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Shape.value
| 
| ```lean
| ∀ (W : Type u), LeanIntent.Shape.{u} W
| ```
| 
| #### LeanIntent.Shape.function
| 
| ```lean
| ∀ (A : Type u), ∀ (B : A → Type u), LeanIntent.Shape.{u} (∀ (x : A), B x)
| ```
| 
| #### LeanIntent.Shape.step
| 
| ```lean
| ∀ (S : Type u), LeanIntent.Shape.{u} (S → S)
| ```
| 
| #### LeanIntent.Shape.stepOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), LeanIntent.Shape.{u} (S → I → S)
| ```
| 
| #### LeanIntent.Shape.action
| 
| ```lean
| ∀ (S : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.actionOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → I → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.bundle
| 
| ```lean
| ∀ {W : Type u}, ∀ {D : Type u}, ∀ (data : W → D), ∀ (first : LeanIntent.Member.{u} W), ∀ (rest : List.{u + 1} (LeanIntent.Member.{u} W)), LeanIntent.Shape.{u} W
| ```
| 
| ### LeanIntent.Member
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Member.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (In : Type u), ∀ (Out : Type u), ∀ (get : W → In → Out), LeanIntent.Member.{u} W
| ```
| 
| ### RxDBVerifySpecification.Spec.CliPathSpec
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (allowTrailing : Bool), ∀ (s : String), ∀ (ok : Bool), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (allowTrailing : Bool) => fun (s : String) => fun (ok : Bool) => Iff (@Eq.{1} Bool ok Bool.true) (RxDBVerifySpecification.Healthy.HealthyCliPath allowTrailing s)
| ```
| 
| ### RxDBVerifySpecification.Healthy.HealthyCliPath
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (allowTrailing : Bool), ∀ (s : String), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (allowTrailing : Bool) => fun (s : String) => @Exists.{1} Bool (fun (isAbs : Bool) => @Exists.{1} Bool (fun (hasTrail : Bool) => @Exists.{1} (List.{0} (List.{0} Char)) (fun (segs : List.{0} (List.{0} Char)) => And (@Eq.{1} Bool hasTrail Bool.true → @Eq.{1} Bool allowTrailing Bool.true) (And (@Ne.{1} (List.{0} (List.{0} Char)) segs (@List.nil.{0} (List.{0} Char))) (And (∀ (seg : List.{0} Char), @Membership.mem.{0, 0} (List.{0} Char) (List.{0} (List.{0} Char)) (@List.instMembership.{0} (List.{0} Char)) segs seg → RxDBVerifySpecification.Healthy.HealthyPathSeg seg) (have body : List.{0} Char := @HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@ite.{1} (List.{0} Char) (@Eq.{1} Bool isAbs Bool.true) (instDecidableEqBool isAbs Bool.true) (@List.cons.{0} Char (Char.ofNat (nat_lit 47)) (@List.nil.{0} Char)) (@List.nil.{0} Char)) (RxDBVerifySpecification.Healthy.joinSlash segs)) (@ite.{1} (List.{0} Char) (@Eq.{1} Bool hasTrail Bool.true) (instDecidableEqBool hasTrail Bool.true) (@List.cons.{0} Char (Char.ofNat (nat_lit 47)) (@List.nil.{0} Char)) (@List.nil.{0} Char)); And (@Eq.{1} String s (String.ofList body)) (And (∀ (c : Char), @Eq.{1} (Option.{0} Char) (@List.head?.{0} Char body) (@Option.some.{0} Char c) → @Eq.{1} Bool (RxDBVerifySpecification.Healthy.isAsciiSpace c) Bool.false) (∀ (c : Char), @Eq.{1} (Option.{0} Char) (@List.getLast?.{0} Char body) (@Option.some.{0} Char c) → @Eq.{1} Bool (RxDBVerifySpecification.Healthy.isAsciiSpace c) Bool.false))))))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.HealthyPathSeg
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (seg : List.{0} Char), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (seg : List.{0} Char) => And (@Ne.{1} (List.{0} Char) seg (@List.nil.{0} Char)) (And (@Ne.{1} (List.{0} Char) seg (@List.cons.{0} Char (Char.ofNat (nat_lit 46)) (@List.nil.{0} Char))) (And (@Ne.{1} (List.{0} Char) seg (@List.cons.{0} Char (Char.ofNat (nat_lit 46)) (@List.cons.{0} Char (Char.ofNat (nat_lit 46)) (@List.nil.{0} Char)))) (∀ (c : Char), @Membership.mem.{0, 0} Char (List.{0} Char) (@List.instMembership.{0} Char) seg c → And (@Ne.{1} Char c (Char.ofNat (nat_lit 47))) (And (@Ne.{1} Char c (Char.ofNat (nat_lit 92))) (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isAsciiControl c) Bool.false)))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.isAsciiControl
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (c : Char), Bool
| ```
| 
| Its value:
| 
| ```lean
| fun (c : Char) => Bool.or (@Decidable.decide (@LT.lt.{0} Nat instLTNat (Char.toNat c) (@OfNat.ofNat.{0} Nat (nat_lit 32) (instOfNatNat (nat_lit 32)))) (Nat.decLt (Char.toNat c) (@OfNat.ofNat.{0} Nat (nat_lit 32) (instOfNatNat (nat_lit 32))))) (@BEq.beq.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (Char.toNat c) (@OfNat.ofNat.{0} Nat (nat_lit 127) (instOfNatNat (nat_lit 127))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.joinSlash
| 
| A definition by structural recursion. It has no universe parameter. Its type:
| 
| ```lean
| List.{0} (List.{0} Char) → List.{0} Char
| ```
| 
| Its value is not printed: Lean compiles a definition by recursion into a term its syntax cannot write. In its place is the equation Lean proves for it, `RxDBVerifySpecification.Healthy.joinSlash.eq_def`, which Lean's kernel checked, stating its value at every argument:
| 
| ```lean
| ∀ (x : List.{0} (List.{0} Char)), @Eq.{1} (List.{0} Char) (RxDBVerifySpecification.Healthy.joinSlash x) (RxDBVerifySpecification.Healthy.joinSlash.match_1.{1} (fun (x_1 : List.{0} (List.{0} Char)) => List.{0} Char) x (fun («_» : Unit) => @List.nil.{0} Char) (fun (seg : List.{0} Char) => seg) (fun (seg : List.{0} Char) => fun (rest : List.{0} (List.{0} Char)) => @HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) seg (@List.cons.{0} Char (Char.ofNat (nat_lit 47)) (RxDBVerifySpecification.Healthy.joinSlash rest))))
| ```
| 
| The equation determines RxDBVerifySpecification.Healthy.joinSlash: Lean accepts a definition by structural recursion only when the right of the equation uses the values of RxDBVerifySpecification.Healthy.joinSlash, and of any function defined together with it, only at structural subterms of the arguments it recurses on, so only one function, or family of functions defined together, satisfies their equations. RxDBVerifySpecification.Healthy.joinSlash and its equation rest on no axiom but Lean's own.
| 
| ### RxDBVerifySpecification.Healthy.joinSlash.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : List.{0} (List.{0} Char) → Sort u_1), ∀ (x : List.{0} (List.{0} Char)), ∀ (h_1 : ∀ («_» : Unit), motive (@List.nil.{0} (List.{0} Char))), ∀ (h_2 : ∀ (seg : List.{0} Char), motive (@List.cons.{0} (List.{0} Char) seg (@List.nil.{0} (List.{0} Char)))), ∀ (h_3 : ∀ (seg : List.{0} Char), ∀ (rest : List.{0} (List.{0} Char)), motive (@List.cons.{0} (List.{0} Char) seg rest)), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : List.{0} (List.{0} Char) → Sort u_1) => fun (x : List.{0} (List.{0} Char)) => fun (h_1 : ∀ («_» : Unit), motive (@List.nil.{0} (List.{0} Char))) => fun (h_2 : ∀ (seg : List.{0} Char), motive (@List.cons.{0} (List.{0} Char) seg (@List.nil.{0} (List.{0} Char)))) => fun (h_3 : ∀ (seg : List.{0} Char), ∀ (rest : List.{0} (List.{0} Char)), motive (@List.cons.{0} (List.{0} Char) seg rest)) => @List.casesOn.{u_1, 0} (List.{0} Char) (fun (x_1 : List.{0} (List.{0} Char)) => motive x_1) x (h_1 Unit.unit) (fun (head : List.{0} Char) => fun (tail : List.{0} (List.{0} Char)) => @RxDBVerifySpecification.Healthy.CalendarInstant.formatChars._sparseCasesOn_1.{u_1, 0} (List.{0} Char) (fun (x_1 : List.{0} (List.{0} Char)) => motive (@List.cons.{0} (List.{0} Char) head x_1)) tail (h_2 head) (fun (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{0} (List.{0} Char) tail)) => h_3 head tail))
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.formatChars._sparseCasesOn_1
| 
| A definition. It has the universe parameters u_1, u, in that order. Its type:
| 
| ```lean
| ∀ {α : Type u}, ∀ {motive : ∀ (t : List.{u} α), Sort u_1}, ∀ (t : List.{u} α), ∀ (nil : motive (@List.nil.{u} α)), (∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α t)), motive t) → motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {α : Type u} => fun {motive : ∀ (t : List.{u} α), Sort u_1} => fun (t : List.{u} α) => fun (nil : motive (@List.nil.{u} α)) => @List.rec.{u_1, u} α (fun (x : List.{u} α) => (∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α x)), motive x) → motive x) (fun («else» : ∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α (@List.nil.{u} α))), motive (@List.nil.{u} α)) => nil) (fun (head : α) => fun (tail : List.{u} α) => fun (tail_ih : (∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α tail)), motive tail) → motive tail) => fun («else» : ∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α (@List.cons.{u} α head tail))), motive (@List.cons.{u} α head tail)) => «else» (@Nat.ne_of_beq_eq_false (Nat.land (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) (Nat.shiftRight (nat_lit 1) (nat_lit 1))) (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) (@Eq.refl.{1} Bool Bool.false))) t
| ```
| 
| ### RxDBVerifySpecification.Healthy.isAsciiSpace
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (c : Char), Bool
| ```
| 
| Its value:
| 
| ```lean
| fun (c : Char) => Bool.or (Bool.or (Bool.or (Bool.or (Bool.or (@BEq.beq.{0} Char (@instBEqOfDecidableEq.{0} Char instDecidableEqChar) c (Char.ofNat (nat_lit 32))) (@BEq.beq.{0} Char (@instBEqOfDecidableEq.{0} Char instDecidableEqChar) c (Char.ofNat (nat_lit 9)))) (@BEq.beq.{0} Char (@instBEqOfDecidableEq.{0} Char instDecidableEqChar) c (Char.ofNat (nat_lit 10)))) (@BEq.beq.{0} Char (@instBEqOfDecidableEq.{0} Char instDecidableEqChar) c (Char.ofNat (nat_lit 13)))) (@BEq.beq.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (Char.toNat c) (@OfNat.ofNat.{0} Nat (nat_lit 11) (instOfNatNat (nat_lit 11))))) (@BEq.beq.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (Char.toNat c) (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12))))
| ```
| 
| ### LeanIntent.IntentRecord.Meets
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => And (@LeanIntent.IntentRecord.Dom.{u} W r w) (@LeanIntent.IntentRecord.Props.{u} W r w)
| ```
| 
| ### LeanIntent.IntentRecord
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.IntentRecord.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (shape : LeanIntent.Shape.{u} W), ∀ (dom : List.{u} (LeanIntent.Clause.{u} W)), ∀ (props : List.{u} (LeanIntent.Clause.{u} W)), ∀ (vocab : List.{u + 1} LeanIntent.Pred.{u}), LeanIntent.IntentRecord.{u} W
| ```
| 
| ### LeanIntent.Clause
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Clause.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (holds : W → Prop), LeanIntent.Clause.{u} W
| ```
| 
| ### LeanIntent.Pred
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Pred.mk
| 
| ```lean
| ∀ (name : String), ∀ (Arg : Type u), ∀ (holds : Arg → Prop), LeanIntent.Pred.{u}
| ```
| 
| ### LeanIntent.IntentRecord.Dom
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (d : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.dom.{u} W r) d → @LeanIntent.Clause.holds.{u} W d w
| ```
| 
| ### LeanIntent.IntentRecord.dom
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Clause.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Clause's constructor, of its argument number 2, a value of LeanIntent.Clause. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Clause.{u} W), W → Prop
| ```
| 
| ### LeanIntent.IntentRecord.Props
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (p : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.props.{u} W r) p → @LeanIntent.Clause.holds.{u} W p w
| ```
| 
| ### LeanIntent.IntentRecord.props
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Consequence.HoldsOf
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (c : LeanIntent.Consequence.{u} W), ∀ (r : LeanIntent.IntentRecord.{u} W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (c : LeanIntent.Consequence.{u} W) => fun (r : LeanIntent.IntentRecord.{u} W) => LeanIntent.Consequence.HoldsOf.match_1.{1} (fun (x : LeanIntent.Consequence.Kind) => Prop) (@LeanIntent.Consequence.kind.{u} W c) (fun («_» : Unit) => ∀ (w : W), @LeanIntent.IntentRecord.Meets.{u} W r w → @LeanIntent.Consequence.holds.{u} W c w) (fun («_» : Unit) => @LeanIntent.HasInstance.{u + 1} W (fun (w : W) => And (@LeanIntent.IntentRecord.Meets.{u} W r w) (@LeanIntent.Consequence.holds.{u} W c w)))
| ```
| 
| ### LeanIntent.Consequence
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (kind : LeanIntent.Consequence.Kind), ∀ (holds : W → Prop), LeanIntent.Consequence.{u} W
| ```
| 
| ### LeanIntent.Consequence.Kind
| 
| An inductive type. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.Kind.entailment
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| #### LeanIntent.Consequence.Kind.possibility
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.HoldsOf.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : LeanIntent.Consequence.Kind → Sort u_1), ∀ (x : LeanIntent.Consequence.Kind), ∀ (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment), ∀ (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : LeanIntent.Consequence.Kind → Sort u_1) => fun (x : LeanIntent.Consequence.Kind) => fun (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment) => fun (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.casesOn.{u_1} (fun (x_1 : LeanIntent.Consequence.Kind) => motive x_1) x (h_1 Unit.unit) (h_2 Unit.unit)
| ```
| 
| ### LeanIntent.Consequence.Kind.casesOn
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u}, ∀ (t : LeanIntent.Consequence.Kind), ∀ (entailment : motive LeanIntent.Consequence.Kind.entailment), ∀ (possibility : motive LeanIntent.Consequence.Kind.possibility), motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u} => fun (t : LeanIntent.Consequence.Kind) => fun (entailment : motive LeanIntent.Consequence.Kind.entailment) => fun (possibility : motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.rec.{u} motive entailment possibility t
| ```
| 
| ### LeanIntent.Consequence.kind
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), W → Prop
| ```
| 
| ### LeanIntent.HasInstance
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ {α : Sort u_1}, ∀ (P : α → Prop), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {α : Sort u_1} => fun (P : α → Prop) => @Exists.{u_1} α (fun (a : α) => P a)
| ```
| 
| ## Lean's own libraries
| 
| The declarations of Lean's own libraries (Init, Std, Lean and Lake) are not printed: they are those of Lean 4.36.0, commit 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9, which made this text. A declaration is counted as Lean's own when Lean found the module that declares it in that release's library directory.
| 
consequence the record's plain restatement
shown as entailment
predicate 1
| the record, as its revision prints it
verdict confirmed
"##

@[expose] def cliPathRootSlashAnswer : String := r##"lean-intent statement 1
kind answer
project rxdb-verify
id confirm-clipath-root-slash-1
date 2026-12-15
words 1
| proceed per your recommendations. and yes i confirm.
by richard
as owner
record RxDBVerifySpecification.Records.cliPathRecord
revision 485
| # The intent record RxDBVerifySpecification.Records.cliPathRecord
| 
| Each statement is printed exactly: as Lean syntax that Lean elaborates back to the term its kernel checks, binder names and metadata aside, from the root namespace with nothing opened. The plain words after it are written by a model and are trusted, not proved.
| 
| ## Shape
| 
| ### The subject
| 
| ```lean
| LeanIntent.Shape.function.{0} Bool (fun (a : Bool) => String → Bool)
| ```
| 
| - **Requires:** A pure total boolean validator mapping allowTrailing : Bool and path : String to Bool.
| - **Rules out:** Partial, IO-dependent, or non-function subjects.
| - **Still allows:** Any total function of type Bool → String → Bool satisfying CliPathSpec.
| - **Freedom O5 leaves:** Unique function up to extensional equality (O5 .eq).
| 
| ## Domain hypotheses
| 
| None.
| 
| ## Properties
| 
| ### accepts a CLI or environment path iff it is canonical with no traversal, control chars, or backslashes
| 
| ```lean
| fun (f : Bool → String → Bool) => ∀ (allowTrailing : Bool), ∀ (s : String), RxDBVerifySpecification.Spec.CliPathSpec allowTrailing s (f allowTrailing s)
| ```
| 
| - **Requires:** For every boolean allowTrailing and every string s, f allowTrailing s = true iff HealthyCliPath allowTrailing s holds: s decomposes into an optional leading '/', one or more non-empty slash-separated segments (none equal to '.' or '..', none containing '/', '\\', or ASCII control chars < 32 or 127), and an optional trailing '/' permitted only when allowTrailing = true, with no leading or trailing ASCII whitespace.
| - **Rules out:** Empty strings, '.', '..' segments, empty segments ('//'), backslashes, ASCII control chars, leading/trailing ASCII whitespace, disallowed trailing '/', bare '/', or refusing any healthy path.
| - **Still allows:** Only the unique total function matching HealthyCliPath at every (allowTrailing, s).
| - **Freedom O5 leaves:** None: two functions meeting this record are extensionally equal (O5 .eq).
| 
| ## Vocabulary
| 
| ### CliPathSpec, a predicate over `Prod.{0, 0} Bool (Prod.{0, 0} String Bool)`
| 
| ```lean
| fun (p : Prod.{0, 0} Bool (Prod.{0, 0} String Bool)) => RxDBVerifySpecification.Spec.CliPathSpec (@Prod.fst.{0, 0} Bool (Prod.{0, 0} String Bool) p) (@Prod.fst.{0, 0} String Bool (@Prod.snd.{0, 0} Bool (Prod.{0, 0} String Bool) p)) (@Prod.snd.{0, 0} String Bool (@Prod.snd.{0, 0} Bool (Prod.{0, 0} String Bool) p))
| ```
| 
| - **Requires:** CliPathSpec allowTrailing s ok holds iff ok = true ↔ HealthyCliPath allowTrailing s.
| - **Rules out:** Disagreement with HealthyCliPath on any input pair.
| - **Still allows:** Exact boolean decision of HealthyCliPath.
| - **Freedom O5 leaves:** Uniquely determines ok for every (allowTrailing, s).
| 
| ## Consequences
| 
| ### rejects_bare_root_slash, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : Bool → String → Bool) => @Eq.{1} Bool (f Bool.true "/") Bool.false
| ```
| 
| - **Requires:** Every function meeting cliPathRecord rejects bare root path "/" even when allowTrailing = true (because HealthyCliPath requires segs ≠ []).
| - **Rules out:** Validators accepting bare "/" when allowTrailing = true (the Step 3 blind reading).
| - **Still allows:** Fail-closed rejection of root directory "/" as a CLI trace or directory argument.
| - **Freedom O5 leaves:** Fork for owner decision: keep bare "/" rejected fail-closed or accept "/" when allowTrailing = true.
| 
| ### refusal_only_on_unhealthy_path, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : Bool → String → Bool) => ∀ (allowTrailing : Bool), ∀ (s : String), @Eq.{1} Bool (f allowTrailing s) Bool.false → Not (RxDBVerifySpecification.Healthy.HealthyCliPath allowTrailing s)
| ```
| 
| - **Requires:** For every allowTrailing and s, whenever a function meeting the record returns false, HealthyCliPath allowTrailing s does not hold.
| - **Rules out:** Extra refusals on canonical healthy paths or always-false validators.
| - **Still allows:** Refusal strictly on non-canonical or unsafe path inputs.
| - **Freedom O5 leaves:** Unhealthy paths always return false.
| 
| ## Definitions the record's meaning reaches
| 
| These are not statements of the record: each is a declaration that a statement above depends on, or that says what it is for a subject to meet the record and for a consequence to hold of it as shown, with everything those depend on in turn. Each is printed in full: its type, a definition's value, or for a definition by structural or well-founded recursion the equation that determines it, and an inductive type's constructors, which for a structure are its fields; a theorem's proof and an opaque constant's value are not, since no term that uses them depends on more than their types. Their plain words are those of the statements that use them.
| 
| ### LeanIntent.Shape
| 
| An inductive type. It has the universe parameter u. Its type:
| 
| ```lean
| Type u → Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 1 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Shape.value
| 
| ```lean
| ∀ (W : Type u), LeanIntent.Shape.{u} W
| ```
| 
| #### LeanIntent.Shape.function
| 
| ```lean
| ∀ (A : Type u), ∀ (B : A → Type u), LeanIntent.Shape.{u} (∀ (x : A), B x)
| ```
| 
| #### LeanIntent.Shape.step
| 
| ```lean
| ∀ (S : Type u), LeanIntent.Shape.{u} (S → S)
| ```
| 
| #### LeanIntent.Shape.stepOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), LeanIntent.Shape.{u} (S → I → S)
| ```
| 
| #### LeanIntent.Shape.action
| 
| ```lean
| ∀ (S : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.actionOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → I → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.bundle
| 
| ```lean
| ∀ {W : Type u}, ∀ {D : Type u}, ∀ (data : W → D), ∀ (first : LeanIntent.Member.{u} W), ∀ (rest : List.{u + 1} (LeanIntent.Member.{u} W)), LeanIntent.Shape.{u} W
| ```
| 
| ### LeanIntent.Member
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Member.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (In : Type u), ∀ (Out : Type u), ∀ (get : W → In → Out), LeanIntent.Member.{u} W
| ```
| 
| ### RxDBVerifySpecification.Spec.CliPathSpec
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (allowTrailing : Bool), ∀ (s : String), ∀ (ok : Bool), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (allowTrailing : Bool) => fun (s : String) => fun (ok : Bool) => Iff (@Eq.{1} Bool ok Bool.true) (RxDBVerifySpecification.Healthy.HealthyCliPath allowTrailing s)
| ```
| 
| ### RxDBVerifySpecification.Healthy.HealthyCliPath
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (allowTrailing : Bool), ∀ (s : String), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (allowTrailing : Bool) => fun (s : String) => @Exists.{1} Bool (fun (isAbs : Bool) => @Exists.{1} Bool (fun (hasTrail : Bool) => @Exists.{1} (List.{0} (List.{0} Char)) (fun (segs : List.{0} (List.{0} Char)) => And (@Eq.{1} Bool hasTrail Bool.true → @Eq.{1} Bool allowTrailing Bool.true) (And (@Ne.{1} (List.{0} (List.{0} Char)) segs (@List.nil.{0} (List.{0} Char))) (And (∀ (seg : List.{0} Char), @Membership.mem.{0, 0} (List.{0} Char) (List.{0} (List.{0} Char)) (@List.instMembership.{0} (List.{0} Char)) segs seg → RxDBVerifySpecification.Healthy.HealthyPathSeg seg) (have body : List.{0} Char := @HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) (@ite.{1} (List.{0} Char) (@Eq.{1} Bool isAbs Bool.true) (instDecidableEqBool isAbs Bool.true) (@List.cons.{0} Char (Char.ofNat (nat_lit 47)) (@List.nil.{0} Char)) (@List.nil.{0} Char)) (RxDBVerifySpecification.Healthy.joinSlash segs)) (@ite.{1} (List.{0} Char) (@Eq.{1} Bool hasTrail Bool.true) (instDecidableEqBool hasTrail Bool.true) (@List.cons.{0} Char (Char.ofNat (nat_lit 47)) (@List.nil.{0} Char)) (@List.nil.{0} Char)); And (@Eq.{1} String s (String.ofList body)) (And (∀ (c : Char), @Eq.{1} (Option.{0} Char) (@List.head?.{0} Char body) (@Option.some.{0} Char c) → @Eq.{1} Bool (RxDBVerifySpecification.Healthy.isAsciiSpace c) Bool.false) (∀ (c : Char), @Eq.{1} (Option.{0} Char) (@List.getLast?.{0} Char body) (@Option.some.{0} Char c) → @Eq.{1} Bool (RxDBVerifySpecification.Healthy.isAsciiSpace c) Bool.false))))))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.HealthyPathSeg
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (seg : List.{0} Char), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (seg : List.{0} Char) => And (@Ne.{1} (List.{0} Char) seg (@List.nil.{0} Char)) (And (@Ne.{1} (List.{0} Char) seg (@List.cons.{0} Char (Char.ofNat (nat_lit 46)) (@List.nil.{0} Char))) (And (@Ne.{1} (List.{0} Char) seg (@List.cons.{0} Char (Char.ofNat (nat_lit 46)) (@List.cons.{0} Char (Char.ofNat (nat_lit 46)) (@List.nil.{0} Char)))) (∀ (c : Char), @Membership.mem.{0, 0} Char (List.{0} Char) (@List.instMembership.{0} Char) seg c → And (@Ne.{1} Char c (Char.ofNat (nat_lit 47))) (And (@Ne.{1} Char c (Char.ofNat (nat_lit 92))) (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isAsciiControl c) Bool.false)))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.isAsciiControl
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (c : Char), Bool
| ```
| 
| Its value:
| 
| ```lean
| fun (c : Char) => Bool.or (@Decidable.decide (@LT.lt.{0} Nat instLTNat (Char.toNat c) (@OfNat.ofNat.{0} Nat (nat_lit 32) (instOfNatNat (nat_lit 32)))) (Nat.decLt (Char.toNat c) (@OfNat.ofNat.{0} Nat (nat_lit 32) (instOfNatNat (nat_lit 32))))) (@BEq.beq.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (Char.toNat c) (@OfNat.ofNat.{0} Nat (nat_lit 127) (instOfNatNat (nat_lit 127))))
| ```
| 
| ### RxDBVerifySpecification.Healthy.joinSlash
| 
| A definition by structural recursion. It has no universe parameter. Its type:
| 
| ```lean
| List.{0} (List.{0} Char) → List.{0} Char
| ```
| 
| Its value is not printed: Lean compiles a definition by recursion into a term its syntax cannot write. In its place is the equation Lean proves for it, `RxDBVerifySpecification.Healthy.joinSlash.eq_def`, which Lean's kernel checked, stating its value at every argument:
| 
| ```lean
| ∀ (x : List.{0} (List.{0} Char)), @Eq.{1} (List.{0} Char) (RxDBVerifySpecification.Healthy.joinSlash x) (RxDBVerifySpecification.Healthy.joinSlash.match_1.{1} (fun (x_1 : List.{0} (List.{0} Char)) => List.{0} Char) x (fun («_» : Unit) => @List.nil.{0} Char) (fun (seg : List.{0} Char) => seg) (fun (seg : List.{0} Char) => fun (rest : List.{0} (List.{0} Char)) => @HAppend.hAppend.{0, 0, 0} (List.{0} Char) (List.{0} Char) (List.{0} Char) (@instHAppendOfAppend.{0} (List.{0} Char) (@List.instAppend.{0} Char)) seg (@List.cons.{0} Char (Char.ofNat (nat_lit 47)) (RxDBVerifySpecification.Healthy.joinSlash rest))))
| ```
| 
| The equation determines RxDBVerifySpecification.Healthy.joinSlash: Lean accepts a definition by structural recursion only when the right of the equation uses the values of RxDBVerifySpecification.Healthy.joinSlash, and of any function defined together with it, only at structural subterms of the arguments it recurses on, so only one function, or family of functions defined together, satisfies their equations. RxDBVerifySpecification.Healthy.joinSlash and its equation rest on no axiom but Lean's own.
| 
| ### RxDBVerifySpecification.Healthy.joinSlash.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : List.{0} (List.{0} Char) → Sort u_1), ∀ (x : List.{0} (List.{0} Char)), ∀ (h_1 : ∀ («_» : Unit), motive (@List.nil.{0} (List.{0} Char))), ∀ (h_2 : ∀ (seg : List.{0} Char), motive (@List.cons.{0} (List.{0} Char) seg (@List.nil.{0} (List.{0} Char)))), ∀ (h_3 : ∀ (seg : List.{0} Char), ∀ (rest : List.{0} (List.{0} Char)), motive (@List.cons.{0} (List.{0} Char) seg rest)), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : List.{0} (List.{0} Char) → Sort u_1) => fun (x : List.{0} (List.{0} Char)) => fun (h_1 : ∀ («_» : Unit), motive (@List.nil.{0} (List.{0} Char))) => fun (h_2 : ∀ (seg : List.{0} Char), motive (@List.cons.{0} (List.{0} Char) seg (@List.nil.{0} (List.{0} Char)))) => fun (h_3 : ∀ (seg : List.{0} Char), ∀ (rest : List.{0} (List.{0} Char)), motive (@List.cons.{0} (List.{0} Char) seg rest)) => @List.casesOn.{u_1, 0} (List.{0} Char) (fun (x_1 : List.{0} (List.{0} Char)) => motive x_1) x (h_1 Unit.unit) (fun (head : List.{0} Char) => fun (tail : List.{0} (List.{0} Char)) => @RxDBVerifySpecification.Healthy.CalendarInstant.formatChars._sparseCasesOn_1.{u_1, 0} (List.{0} Char) (fun (x_1 : List.{0} (List.{0} Char)) => motive (@List.cons.{0} (List.{0} Char) head x_1)) tail (h_2 head) (fun (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{0} (List.{0} Char) tail)) => h_3 head tail))
| ```
| 
| ### RxDBVerifySpecification.Healthy.CalendarInstant.formatChars._sparseCasesOn_1
| 
| A definition. It has the universe parameters u_1, u, in that order. Its type:
| 
| ```lean
| ∀ {α : Type u}, ∀ {motive : ∀ (t : List.{u} α), Sort u_1}, ∀ (t : List.{u} α), ∀ (nil : motive (@List.nil.{u} α)), (∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α t)), motive t) → motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {α : Type u} => fun {motive : ∀ (t : List.{u} α), Sort u_1} => fun (t : List.{u} α) => fun (nil : motive (@List.nil.{u} α)) => @List.rec.{u_1, u} α (fun (x : List.{u} α) => (∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α x)), motive x) → motive x) (fun («else» : ∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α (@List.nil.{u} α))), motive (@List.nil.{u} α)) => nil) (fun (head : α) => fun (tail : List.{u} α) => fun (tail_ih : (∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α tail)), motive tail) → motive tail) => fun («else» : ∀ (h : Nat.hasNotBit (nat_lit 1) (@List.ctorIdx.{u} α (@List.cons.{u} α head tail))), motive (@List.cons.{u} α head tail)) => «else» (@Nat.ne_of_beq_eq_false (Nat.land (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) (Nat.shiftRight (nat_lit 1) (nat_lit 1))) (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) (@Eq.refl.{1} Bool Bool.false))) t
| ```
| 
| ### RxDBVerifySpecification.Healthy.isAsciiSpace
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (c : Char), Bool
| ```
| 
| Its value:
| 
| ```lean
| fun (c : Char) => Bool.or (Bool.or (Bool.or (Bool.or (Bool.or (@BEq.beq.{0} Char (@instBEqOfDecidableEq.{0} Char instDecidableEqChar) c (Char.ofNat (nat_lit 32))) (@BEq.beq.{0} Char (@instBEqOfDecidableEq.{0} Char instDecidableEqChar) c (Char.ofNat (nat_lit 9)))) (@BEq.beq.{0} Char (@instBEqOfDecidableEq.{0} Char instDecidableEqChar) c (Char.ofNat (nat_lit 10)))) (@BEq.beq.{0} Char (@instBEqOfDecidableEq.{0} Char instDecidableEqChar) c (Char.ofNat (nat_lit 13)))) (@BEq.beq.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (Char.toNat c) (@OfNat.ofNat.{0} Nat (nat_lit 11) (instOfNatNat (nat_lit 11))))) (@BEq.beq.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (Char.toNat c) (@OfNat.ofNat.{0} Nat (nat_lit 12) (instOfNatNat (nat_lit 12))))
| ```
| 
| ### LeanIntent.IntentRecord.Meets
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => And (@LeanIntent.IntentRecord.Dom.{u} W r w) (@LeanIntent.IntentRecord.Props.{u} W r w)
| ```
| 
| ### LeanIntent.IntentRecord
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.IntentRecord.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (shape : LeanIntent.Shape.{u} W), ∀ (dom : List.{u} (LeanIntent.Clause.{u} W)), ∀ (props : List.{u} (LeanIntent.Clause.{u} W)), ∀ (vocab : List.{u + 1} LeanIntent.Pred.{u}), LeanIntent.IntentRecord.{u} W
| ```
| 
| ### LeanIntent.Clause
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Clause.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (holds : W → Prop), LeanIntent.Clause.{u} W
| ```
| 
| ### LeanIntent.Pred
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Pred.mk
| 
| ```lean
| ∀ (name : String), ∀ (Arg : Type u), ∀ (holds : Arg → Prop), LeanIntent.Pred.{u}
| ```
| 
| ### LeanIntent.IntentRecord.Dom
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (d : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.dom.{u} W r) d → @LeanIntent.Clause.holds.{u} W d w
| ```
| 
| ### LeanIntent.IntentRecord.dom
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Clause.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Clause's constructor, of its argument number 2, a value of LeanIntent.Clause. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Clause.{u} W), W → Prop
| ```
| 
| ### LeanIntent.IntentRecord.Props
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (p : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.props.{u} W r) p → @LeanIntent.Clause.holds.{u} W p w
| ```
| 
| ### LeanIntent.IntentRecord.props
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Consequence.HoldsOf
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (c : LeanIntent.Consequence.{u} W), ∀ (r : LeanIntent.IntentRecord.{u} W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (c : LeanIntent.Consequence.{u} W) => fun (r : LeanIntent.IntentRecord.{u} W) => LeanIntent.Consequence.HoldsOf.match_1.{1} (fun (x : LeanIntent.Consequence.Kind) => Prop) (@LeanIntent.Consequence.kind.{u} W c) (fun («_» : Unit) => ∀ (w : W), @LeanIntent.IntentRecord.Meets.{u} W r w → @LeanIntent.Consequence.holds.{u} W c w) (fun («_» : Unit) => @LeanIntent.HasInstance.{u + 1} W (fun (w : W) => And (@LeanIntent.IntentRecord.Meets.{u} W r w) (@LeanIntent.Consequence.holds.{u} W c w)))
| ```
| 
| ### LeanIntent.Consequence
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (kind : LeanIntent.Consequence.Kind), ∀ (holds : W → Prop), LeanIntent.Consequence.{u} W
| ```
| 
| ### LeanIntent.Consequence.Kind
| 
| An inductive type. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.Kind.entailment
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| #### LeanIntent.Consequence.Kind.possibility
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.HoldsOf.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : LeanIntent.Consequence.Kind → Sort u_1), ∀ (x : LeanIntent.Consequence.Kind), ∀ (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment), ∀ (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : LeanIntent.Consequence.Kind → Sort u_1) => fun (x : LeanIntent.Consequence.Kind) => fun (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment) => fun (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.casesOn.{u_1} (fun (x_1 : LeanIntent.Consequence.Kind) => motive x_1) x (h_1 Unit.unit) (h_2 Unit.unit)
| ```
| 
| ### LeanIntent.Consequence.Kind.casesOn
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u}, ∀ (t : LeanIntent.Consequence.Kind), ∀ (entailment : motive LeanIntent.Consequence.Kind.entailment), ∀ (possibility : motive LeanIntent.Consequence.Kind.possibility), motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u} => fun (t : LeanIntent.Consequence.Kind) => fun (entailment : motive LeanIntent.Consequence.Kind.entailment) => fun (possibility : motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.rec.{u} motive entailment possibility t
| ```
| 
| ### LeanIntent.Consequence.kind
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), W → Prop
| ```
| 
| ### LeanIntent.HasInstance
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ {α : Sort u_1}, ∀ (P : α → Prop), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {α : Sort u_1} => fun (P : α → Prop) => @Exists.{u_1} α (fun (a : α) => P a)
| ```
| 
| ## Lean's own libraries
| 
| The declarations of Lean's own libraries (Init, Std, Lean and Lake) are not printed: they are those of Lean 4.36.0, commit 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9, which made this text. A declaration is counted as Lean's own when Lean found the module that declares it in that release's library directory.
| 
consequence rejects_bare_root_slash
shown as entailment
predicate 376
| # A consequence's predicate
| 
| Printed exactly: as Lean syntax that Lean elaborates back to the term its kernel checks, binder names and metadata aside, from the root namespace with nothing opened.
| 
| ```lean
| fun (f : Bool → String → Bool) => @Eq.{1} Bool (f Bool.true "/") Bool.false
| ```
| 
| ## Definitions the predicate reaches
| 
| Each is printed in full, as in the rendering of a record, with what an answer to it asks of every later revision (`LeanIntent.Answer.KeptBy`).
| 
| ### LeanIntent.Answer.KeptBy
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (a : LeanIntent.Answer.{u} W), ∀ (r : LeanIntent.IntentRecord.{u} W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (a : LeanIntent.Answer.{u} W) => fun (r : LeanIntent.IntentRecord.{u} W) => LeanIntent.Answer.KeptBy.match_1.{1} (fun (x : LeanIntent.Consequence.Kind) => fun (x_1 : LeanIntent.Verdict) => Prop) (@LeanIntent.Consequence.kind.{u} W (@LeanIntent.Answer.consequence.{u} W a)) (@LeanIntent.Answer.verdict.{u} W a) (fun («_» : Unit) => ∀ (w : W), @LeanIntent.IntentRecord.Meets.{u} W r w → @LeanIntent.Consequence.holds.{u} W (@LeanIntent.Answer.consequence.{u} W a) w) (fun («_» : Unit) => @LeanIntent.HasInstance.{u + 1} W (fun (w : W) => And (@LeanIntent.IntentRecord.Meets.{u} W r w) (Not (@LeanIntent.Consequence.holds.{u} W (@LeanIntent.Answer.consequence.{u} W a) w)))) (fun («_» : Unit) => @LeanIntent.HasInstance.{u + 1} W (fun (w : W) => And (@LeanIntent.IntentRecord.Meets.{u} W r w) (@LeanIntent.Consequence.holds.{u} W (@LeanIntent.Answer.consequence.{u} W a) w))) (fun («_» : Unit) => ∀ (w : W), @LeanIntent.IntentRecord.Meets.{u} W r w → Not (@LeanIntent.Consequence.holds.{u} W (@LeanIntent.Answer.consequence.{u} W a) w))
| ```
| 
| ### LeanIntent.Answer
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Answer.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (consequence : LeanIntent.Consequence.{u} W), ∀ (verdict : LeanIntent.Verdict), LeanIntent.Answer.{u} W
| ```
| 
| ### LeanIntent.Consequence
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (kind : LeanIntent.Consequence.Kind), ∀ (holds : W → Prop), LeanIntent.Consequence.{u} W
| ```
| 
| ### LeanIntent.Consequence.Kind
| 
| An inductive type. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.Kind.entailment
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| #### LeanIntent.Consequence.Kind.possibility
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Verdict
| 
| An inductive type. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Verdict.confirmed
| 
| ```lean
| LeanIntent.Verdict
| ```
| 
| #### LeanIntent.Verdict.declined
| 
| ```lean
| LeanIntent.Verdict
| ```
| 
| ### LeanIntent.IntentRecord
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.IntentRecord.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (shape : LeanIntent.Shape.{u} W), ∀ (dom : List.{u} (LeanIntent.Clause.{u} W)), ∀ (props : List.{u} (LeanIntent.Clause.{u} W)), ∀ (vocab : List.{u + 1} LeanIntent.Pred.{u}), LeanIntent.IntentRecord.{u} W
| ```
| 
| ### LeanIntent.Shape
| 
| An inductive type. It has the universe parameter u. Its type:
| 
| ```lean
| Type u → Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 1 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Shape.value
| 
| ```lean
| ∀ (W : Type u), LeanIntent.Shape.{u} W
| ```
| 
| #### LeanIntent.Shape.function
| 
| ```lean
| ∀ (A : Type u), ∀ (B : A → Type u), LeanIntent.Shape.{u} (∀ (x : A), B x)
| ```
| 
| #### LeanIntent.Shape.step
| 
| ```lean
| ∀ (S : Type u), LeanIntent.Shape.{u} (S → S)
| ```
| 
| #### LeanIntent.Shape.stepOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), LeanIntent.Shape.{u} (S → I → S)
| ```
| 
| #### LeanIntent.Shape.action
| 
| ```lean
| ∀ (S : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.actionOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → I → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.bundle
| 
| ```lean
| ∀ {W : Type u}, ∀ {D : Type u}, ∀ (data : W → D), ∀ (first : LeanIntent.Member.{u} W), ∀ (rest : List.{u + 1} (LeanIntent.Member.{u} W)), LeanIntent.Shape.{u} W
| ```
| 
| ### LeanIntent.Member
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Member.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (In : Type u), ∀ (Out : Type u), ∀ (get : W → In → Out), LeanIntent.Member.{u} W
| ```
| 
| ### LeanIntent.Clause
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Clause.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (holds : W → Prop), LeanIntent.Clause.{u} W
| ```
| 
| ### LeanIntent.Pred
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Pred.mk
| 
| ```lean
| ∀ (name : String), ∀ (Arg : Type u), ∀ (holds : Arg → Prop), LeanIntent.Pred.{u}
| ```
| 
| ### LeanIntent.Answer.KeptBy.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : LeanIntent.Consequence.Kind → LeanIntent.Verdict → Sort u_1), ∀ (x : LeanIntent.Consequence.Kind), ∀ (x_1 : LeanIntent.Verdict), ∀ (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment LeanIntent.Verdict.confirmed), ∀ (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment LeanIntent.Verdict.declined), ∀ (h_3 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility LeanIntent.Verdict.confirmed), ∀ (h_4 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility LeanIntent.Verdict.declined), motive x x_1
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : LeanIntent.Consequence.Kind → LeanIntent.Verdict → Sort u_1) => fun (x : LeanIntent.Consequence.Kind) => fun (x_1 : LeanIntent.Verdict) => fun (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment LeanIntent.Verdict.confirmed) => fun (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment LeanIntent.Verdict.declined) => fun (h_3 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility LeanIntent.Verdict.confirmed) => fun (h_4 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility LeanIntent.Verdict.declined) => @LeanIntent.Consequence.Kind.casesOn.{u_1} (fun (x_2 : LeanIntent.Consequence.Kind) => motive x_2 x_1) x (@LeanIntent.Verdict.casesOn.{u_1} (fun (x_2 : LeanIntent.Verdict) => motive LeanIntent.Consequence.Kind.entailment x_2) x_1 (h_1 Unit.unit) (h_2 Unit.unit)) (@LeanIntent.Verdict.casesOn.{u_1} (fun (x_2 : LeanIntent.Verdict) => motive LeanIntent.Consequence.Kind.possibility x_2) x_1 (h_3 Unit.unit) (h_4 Unit.unit))
| ```
| 
| ### LeanIntent.Consequence.Kind.casesOn
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u}, ∀ (t : LeanIntent.Consequence.Kind), ∀ (entailment : motive LeanIntent.Consequence.Kind.entailment), ∀ (possibility : motive LeanIntent.Consequence.Kind.possibility), motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u} => fun (t : LeanIntent.Consequence.Kind) => fun (entailment : motive LeanIntent.Consequence.Kind.entailment) => fun (possibility : motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.rec.{u} motive entailment possibility t
| ```
| 
| ### LeanIntent.Verdict.casesOn
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {motive : ∀ (t : LeanIntent.Verdict), Sort u}, ∀ (t : LeanIntent.Verdict), ∀ (confirmed : motive LeanIntent.Verdict.confirmed), ∀ (declined : motive LeanIntent.Verdict.declined), motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {motive : ∀ (t : LeanIntent.Verdict), Sort u} => fun (t : LeanIntent.Verdict) => fun (confirmed : motive LeanIntent.Verdict.confirmed) => fun (declined : motive LeanIntent.Verdict.declined) => @LeanIntent.Verdict.rec.{u} motive confirmed declined t
| ```
| 
| ### LeanIntent.Consequence.kind
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Answer.consequence
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 1, counted after the parameters in the type of LeanIntent.Answer's constructor, of its argument number 2, a value of LeanIntent.Answer. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Answer.{u} W), LeanIntent.Consequence.{u} W
| ```
| 
| ### LeanIntent.Answer.verdict
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Answer's constructor, of its argument number 2, a value of LeanIntent.Answer. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Answer.{u} W), LeanIntent.Verdict
| ```
| 
| ### LeanIntent.IntentRecord.Meets
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => And (@LeanIntent.IntentRecord.Dom.{u} W r w) (@LeanIntent.IntentRecord.Props.{u} W r w)
| ```
| 
| ### LeanIntent.IntentRecord.Dom
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (d : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.dom.{u} W r) d → @LeanIntent.Clause.holds.{u} W d w
| ```
| 
| ### LeanIntent.IntentRecord.dom
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Clause.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Clause's constructor, of its argument number 2, a value of LeanIntent.Clause. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Clause.{u} W), W → Prop
| ```
| 
| ### LeanIntent.IntentRecord.Props
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (p : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.props.{u} W r) p → @LeanIntent.Clause.holds.{u} W p w
| ```
| 
| ### LeanIntent.IntentRecord.props
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Consequence.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), W → Prop
| ```
| 
| ### LeanIntent.HasInstance
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ {α : Sort u_1}, ∀ (P : α → Prop), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {α : Sort u_1} => fun (P : α → Prop) => @Exists.{u_1} α (fun (a : α) => P a)
| ```
| 
| ## Lean's own libraries
| 
| The declarations of Lean's own libraries (Init, Std, Lean and Lake) are not printed: they are those of Lean 4.36.0, commit 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9, which made this text. A declaration is counted as Lean's own when Lean found the module that declares it in that release's library directory.
| 
verdict confirmed
"##

@[expose] def tlaIdentRestatementAnswer : String := r##"lean-intent statement 1
kind answer
project rxdb-verify
id confirm-tlaident-restatement-1
date 2026-12-15
words 1
| proceed per your recommendations. and yes i confirm.
by richard
as owner
record RxDBVerifySpecification.Records.tlaIdentRecord
revision 427
| # The intent record RxDBVerifySpecification.Records.tlaIdentRecord
| 
| Each statement is printed exactly: as Lean syntax that Lean elaborates back to the term its kernel checks, binder names and metadata aside, from the root namespace with nothing opened. The plain words after it are written by a model and are trusted, not proved.
| 
| ## Shape
| 
| ### The subject
| 
| ```lean
| LeanIntent.Shape.function.{0} Bool (fun (a : Bool) => String → Bool)
| ```
| 
| - **Requires:** A pure total boolean validator mapping allowEmpty : Bool and ident : String to Bool.
| - **Rules out:** Partial, IO-dependent, or non-function subjects.
| - **Still allows:** Any total function of type Bool → String → Bool satisfying TlaIdentSpec.
| - **Freedom O5 leaves:** Unique function up to extensional equality (O5 .eq).
| 
| ## Domain hypotheses
| 
| None.
| 
| ## Properties
| 
| ### accepts a TLA+ identifier string iff it uses closed safe ASCII characters within 128 bytes
| 
| ```lean
| fun (f : Bool → String → Bool) => ∀ (allowEmpty : Bool), ∀ (s : String), RxDBVerifySpecification.Spec.TlaIdentSpec allowEmpty s (f allowEmpty s)
| ```
| 
| - **Requires:** For every boolean allowEmpty and every string s, f allowEmpty s = true iff HealthyTlaIdent allowEmpty s holds: either allowEmpty = true or s is non-empty, s has at most 128 characters, and every character is in the closed ASCII set [A-Za-z0-9_.:/@-].
| - **Rules out:** Empty strings when allowEmpty = false, strings longer than 128 characters, quotes, backslashes, newlines, carriage returns, spaces, control characters, non-ASCII characters, or refusing any healthy identifier.
| - **Still allows:** Only the unique total function matching HealthyTlaIdent at every (allowEmpty, s).
| - **Freedom O5 leaves:** None: two functions meeting this record are extensionally equal (O5 .eq).
| 
| ## Vocabulary
| 
| ### TlaIdentSpec, a predicate over `Prod.{0, 0} Bool (Prod.{0, 0} String Bool)`
| 
| ```lean
| fun (p : Prod.{0, 0} Bool (Prod.{0, 0} String Bool)) => RxDBVerifySpecification.Spec.TlaIdentSpec (@Prod.fst.{0, 0} Bool (Prod.{0, 0} String Bool) p) (@Prod.fst.{0, 0} String Bool (@Prod.snd.{0, 0} Bool (Prod.{0, 0} String Bool) p)) (@Prod.snd.{0, 0} String Bool (@Prod.snd.{0, 0} Bool (Prod.{0, 0} String Bool) p))
| ```
| 
| - **Requires:** TlaIdentSpec allowEmpty s ok holds iff ok = true ↔ HealthyTlaIdent allowEmpty s.
| - **Rules out:** Disagreement with HealthyTlaIdent on any input pair.
| - **Still allows:** Exact boolean decision of HealthyTlaIdent.
| - **Freedom O5 leaves:** Uniquely determines ok for every (allowEmpty, s).
| 
| ## Consequences
| 
| ### accepted_strings_free_of_tla_splice_hazards, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : Bool → String → Bool) => ∀ (allowEmpty : Bool), ∀ (s : String), @Eq.{1} Bool (f allowEmpty s) Bool.true → ∀ (c : Char), @Membership.mem.{0, 0} Char (List.{0} Char) (@List.instMembership.{0} Char) (String.toList s) c → And (@Ne.{1} Char c (Char.ofNat (nat_lit 34))) (And (@Ne.{1} Char c (Char.ofNat (nat_lit 92))) (And (@Ne.{1} Char c (Char.ofNat (nat_lit 10))) (And (@Ne.{1} Char c (Char.ofNat (nat_lit 13))) (@Eq.{1} Bool (RxDBVerifySpecification.Healthy.isAsciiControl c) Bool.false))))
| ```
| 
| - **Requires:** For every allowEmpty and s accepted by f, no character of s is double-quote, backslash, LF, CR, or any ASCII control character.
| - **Rules out:** TLA+ string-literal splice injection via emitted TraceData.tla string constants.
| - **Still allows:** Direct quoting of validated strings inside generated TLA+ records.
| - **Freedom O5 leaves:** Closed safe ASCII alphabet guarantees zero TLA+ literal escape hazards.
| 
| ### refusal_only_on_unhealthy_ident, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : Bool → String → Bool) => ∀ (allowEmpty : Bool), ∀ (s : String), @Eq.{1} Bool (f allowEmpty s) Bool.false → Not (RxDBVerifySpecification.Healthy.HealthyTlaIdent allowEmpty s)
| ```
| 
| - **Requires:** For every allowEmpty and s, whenever f returns false, HealthyTlaIdent allowEmpty s does not hold.
| - **Rules out:** Extra refusals on safe identifiers or always-false validators.
| - **Still allows:** Refusal strictly on empty (when disallowed), oversized, or unsafe strings.
| - **Freedom O5 leaves:** Unhealthy identifiers always return false.
| 
| ## Definitions the record's meaning reaches
| 
| These are not statements of the record: each is a declaration that a statement above depends on, or that says what it is for a subject to meet the record and for a consequence to hold of it as shown, with everything those depend on in turn. Each is printed in full: its type, a definition's value, or for a definition by structural or well-founded recursion the equation that determines it, and an inductive type's constructors, which for a structure are its fields; a theorem's proof and an opaque constant's value are not, since no term that uses them depends on more than their types. Their plain words are those of the statements that use them.
| 
| ### LeanIntent.Shape
| 
| An inductive type. It has the universe parameter u. Its type:
| 
| ```lean
| Type u → Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 1 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Shape.value
| 
| ```lean
| ∀ (W : Type u), LeanIntent.Shape.{u} W
| ```
| 
| #### LeanIntent.Shape.function
| 
| ```lean
| ∀ (A : Type u), ∀ (B : A → Type u), LeanIntent.Shape.{u} (∀ (x : A), B x)
| ```
| 
| #### LeanIntent.Shape.step
| 
| ```lean
| ∀ (S : Type u), LeanIntent.Shape.{u} (S → S)
| ```
| 
| #### LeanIntent.Shape.stepOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), LeanIntent.Shape.{u} (S → I → S)
| ```
| 
| #### LeanIntent.Shape.action
| 
| ```lean
| ∀ (S : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.actionOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → I → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.bundle
| 
| ```lean
| ∀ {W : Type u}, ∀ {D : Type u}, ∀ (data : W → D), ∀ (first : LeanIntent.Member.{u} W), ∀ (rest : List.{u + 1} (LeanIntent.Member.{u} W)), LeanIntent.Shape.{u} W
| ```
| 
| ### LeanIntent.Member
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Member.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (In : Type u), ∀ (Out : Type u), ∀ (get : W → In → Out), LeanIntent.Member.{u} W
| ```
| 
| ### RxDBVerifySpecification.Spec.TlaIdentSpec
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (allowEmpty : Bool), ∀ (s : String), ∀ (ok : Bool), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (allowEmpty : Bool) => fun (s : String) => fun (ok : Bool) => Iff (@Eq.{1} Bool ok Bool.true) (RxDBVerifySpecification.Healthy.HealthyTlaIdent allowEmpty s)
| ```
| 
| ### RxDBVerifySpecification.Healthy.HealthyTlaIdent
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (allowEmpty : Bool), ∀ (s : String), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (allowEmpty : Bool) => fun (s : String) => And (Or (@Eq.{1} Bool allowEmpty Bool.true) (@Ne.{1} (List.{0} Char) (String.toList s) (@List.nil.{0} Char))) (And (@LE.le.{0} Nat instLENat (@List.length.{0} Char (String.toList s)) (@OfNat.ofNat.{0} Nat (nat_lit 128) (instOfNatNat (nat_lit 128)))) (∀ (c : Char), @Membership.mem.{0, 0} Char (List.{0} Char) (@List.instMembership.{0} Char) (String.toList s) c → @Eq.{1} Bool (RxDBVerifySpecification.Healthy.isSafeTlaChar c) Bool.true))
| ```
| 
| ### RxDBVerifySpecification.Healthy.isSafeTlaChar
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (c : Char), Bool
| ```
| 
| Its value:
| 
| ```lean
| fun (c : Char) => Bool.or (Bool.or (Bool.or (Bool.or (Bool.or (Bool.or (Bool.or (Bool.or (Bool.and (@Decidable.decide (@LE.le.{0} Char Char.instLE (Char.ofNat (nat_lit 65)) c) (Char.instDecidableLe (Char.ofNat (nat_lit 65)) c)) (@Decidable.decide (@LE.le.{0} Char Char.instLE c (Char.ofNat (nat_lit 90))) (Char.instDecidableLe c (Char.ofNat (nat_lit 90))))) (Bool.and (@Decidable.decide (@LE.le.{0} Char Char.instLE (Char.ofNat (nat_lit 97)) c) (Char.instDecidableLe (Char.ofNat (nat_lit 97)) c)) (@Decidable.decide (@LE.le.{0} Char Char.instLE c (Char.ofNat (nat_lit 122))) (Char.instDecidableLe c (Char.ofNat (nat_lit 122)))))) (Bool.and (@Decidable.decide (@LE.le.{0} Char Char.instLE (Char.ofNat (nat_lit 48)) c) (Char.instDecidableLe (Char.ofNat (nat_lit 48)) c)) (@Decidable.decide (@LE.le.{0} Char Char.instLE c (Char.ofNat (nat_lit 57))) (Char.instDecidableLe c (Char.ofNat (nat_lit 57)))))) (@BEq.beq.{0} Char (@instBEqOfDecidableEq.{0} Char instDecidableEqChar) c (Char.ofNat (nat_lit 95)))) (@BEq.beq.{0} Char (@instBEqOfDecidableEq.{0} Char instDecidableEqChar) c (Char.ofNat (nat_lit 46)))) (@BEq.beq.{0} Char (@instBEqOfDecidableEq.{0} Char instDecidableEqChar) c (Char.ofNat (nat_lit 58)))) (@BEq.beq.{0} Char (@instBEqOfDecidableEq.{0} Char instDecidableEqChar) c (Char.ofNat (nat_lit 47)))) (@BEq.beq.{0} Char (@instBEqOfDecidableEq.{0} Char instDecidableEqChar) c (Char.ofNat (nat_lit 64)))) (@BEq.beq.{0} Char (@instBEqOfDecidableEq.{0} Char instDecidableEqChar) c (Char.ofNat (nat_lit 45)))
| ```
| 
| ### RxDBVerifySpecification.Healthy.isAsciiControl
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (c : Char), Bool
| ```
| 
| Its value:
| 
| ```lean
| fun (c : Char) => Bool.or (@Decidable.decide (@LT.lt.{0} Nat instLTNat (Char.toNat c) (@OfNat.ofNat.{0} Nat (nat_lit 32) (instOfNatNat (nat_lit 32)))) (Nat.decLt (Char.toNat c) (@OfNat.ofNat.{0} Nat (nat_lit 32) (instOfNatNat (nat_lit 32))))) (@BEq.beq.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (Char.toNat c) (@OfNat.ofNat.{0} Nat (nat_lit 127) (instOfNatNat (nat_lit 127))))
| ```
| 
| ### LeanIntent.IntentRecord.Meets
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => And (@LeanIntent.IntentRecord.Dom.{u} W r w) (@LeanIntent.IntentRecord.Props.{u} W r w)
| ```
| 
| ### LeanIntent.IntentRecord
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.IntentRecord.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (shape : LeanIntent.Shape.{u} W), ∀ (dom : List.{u} (LeanIntent.Clause.{u} W)), ∀ (props : List.{u} (LeanIntent.Clause.{u} W)), ∀ (vocab : List.{u + 1} LeanIntent.Pred.{u}), LeanIntent.IntentRecord.{u} W
| ```
| 
| ### LeanIntent.Clause
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Clause.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (holds : W → Prop), LeanIntent.Clause.{u} W
| ```
| 
| ### LeanIntent.Pred
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Pred.mk
| 
| ```lean
| ∀ (name : String), ∀ (Arg : Type u), ∀ (holds : Arg → Prop), LeanIntent.Pred.{u}
| ```
| 
| ### LeanIntent.IntentRecord.Dom
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (d : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.dom.{u} W r) d → @LeanIntent.Clause.holds.{u} W d w
| ```
| 
| ### LeanIntent.IntentRecord.dom
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Clause.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Clause's constructor, of its argument number 2, a value of LeanIntent.Clause. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Clause.{u} W), W → Prop
| ```
| 
| ### LeanIntent.IntentRecord.Props
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (p : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.props.{u} W r) p → @LeanIntent.Clause.holds.{u} W p w
| ```
| 
| ### LeanIntent.IntentRecord.props
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Consequence.HoldsOf
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (c : LeanIntent.Consequence.{u} W), ∀ (r : LeanIntent.IntentRecord.{u} W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (c : LeanIntent.Consequence.{u} W) => fun (r : LeanIntent.IntentRecord.{u} W) => LeanIntent.Consequence.HoldsOf.match_1.{1} (fun (x : LeanIntent.Consequence.Kind) => Prop) (@LeanIntent.Consequence.kind.{u} W c) (fun («_» : Unit) => ∀ (w : W), @LeanIntent.IntentRecord.Meets.{u} W r w → @LeanIntent.Consequence.holds.{u} W c w) (fun («_» : Unit) => @LeanIntent.HasInstance.{u + 1} W (fun (w : W) => And (@LeanIntent.IntentRecord.Meets.{u} W r w) (@LeanIntent.Consequence.holds.{u} W c w)))
| ```
| 
| ### LeanIntent.Consequence
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (kind : LeanIntent.Consequence.Kind), ∀ (holds : W → Prop), LeanIntent.Consequence.{u} W
| ```
| 
| ### LeanIntent.Consequence.Kind
| 
| An inductive type. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.Kind.entailment
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| #### LeanIntent.Consequence.Kind.possibility
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.HoldsOf.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : LeanIntent.Consequence.Kind → Sort u_1), ∀ (x : LeanIntent.Consequence.Kind), ∀ (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment), ∀ (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : LeanIntent.Consequence.Kind → Sort u_1) => fun (x : LeanIntent.Consequence.Kind) => fun (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment) => fun (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.casesOn.{u_1} (fun (x_1 : LeanIntent.Consequence.Kind) => motive x_1) x (h_1 Unit.unit) (h_2 Unit.unit)
| ```
| 
| ### LeanIntent.Consequence.Kind.casesOn
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u}, ∀ (t : LeanIntent.Consequence.Kind), ∀ (entailment : motive LeanIntent.Consequence.Kind.entailment), ∀ (possibility : motive LeanIntent.Consequence.Kind.possibility), motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u} => fun (t : LeanIntent.Consequence.Kind) => fun (entailment : motive LeanIntent.Consequence.Kind.entailment) => fun (possibility : motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.rec.{u} motive entailment possibility t
| ```
| 
| ### LeanIntent.Consequence.kind
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), W → Prop
| ```
| 
| ### LeanIntent.HasInstance
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ {α : Sort u_1}, ∀ (P : α → Prop), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {α : Sort u_1} => fun (P : α → Prop) => @Exists.{u_1} α (fun (a : α) => P a)
| ```
| 
| ## Lean's own libraries
| 
| The declarations of Lean's own libraries (Init, Std, Lean and Lake) are not printed: they are those of Lean 4.36.0, commit 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9, which made this text. A declaration is counted as Lean's own when Lean found the module that declares it in that release's library directory.
| 
consequence the record's plain restatement
shown as entailment
predicate 1
| the record, as its revision prints it
verdict confirmed
"##

@[expose] def ordinalCompressRestatementAnswer : String := r##"lean-intent statement 1
kind answer
project rxdb-verify
id confirm-ordinal-restatement-1
date 2026-12-15
words 1
| proceed per your recommendations. and yes i confirm.
by richard
as owner
record RxDBVerifySpecification.Records.ordinalCompressRecord
revision 446
| # The intent record RxDBVerifySpecification.Records.ordinalCompressRecord
| 
| Each statement is printed exactly: as Lean syntax that Lean elaborates back to the term its kernel checks, binder names and metadata aside, from the root namespace with nothing opened. The plain words after it are written by a model and are trusted, not proved.
| 
| ## Shape
| 
| ### The subject
| 
| ```lean
| LeanIntent.Shape.function.{0} (List.{0} String) (fun (a : List.{0} String) => List.{0} (Prod.{0, 0} String Nat))
| ```
| 
| - **Requires:** A pure total function mapping List String to List (String × Nat).
| - **Rules out:** Partial, effectful, or non-function subjects.
| - **Still allows:** Any total function satisfying all three compression properties.
| - **Freedom O5 leaves:** Unique function up to extensional equality (O5 .eq).
| 
| ## Domain hypotheses
| 
| None.
| 
| ## Properties
| 
| ### keys are strictly ascending in ordinal string order
| 
| ```lean
| fun (f : List.{0} String → List.{0} (Prod.{0, 0} String Nat)) => ∀ (xs : List.{0} String), RxDBVerifySpecification.Spec.KeysSortedStr (f xs)
| ```
| 
| - **Requires:** For every input list xs, the first components (keys) of f xs are strictly ascending under String.< (UTF-8 ordinal order).
| - **Rules out:** Unsorted outputs or duplicate keys in f xs.
| - **Still allows:** Strictly increasing deduplicated key lists.
| - **Freedom O5 leaves:** Combined with ExactKeysStr and ContiguousIdsStr, leaves zero freedom (O5 .eq).
| 
| ### preserves the exact set of distinct input keys
| 
| ```lean
| fun (f : List.{0} String → List.{0} (Prod.{0, 0} String Nat)) => ∀ (xs : List.{0} String), RxDBVerifySpecification.Spec.ExactKeysStr xs (f xs)
| ```
| 
| - **Requires:** For every input list xs and every string x, x belongs to xs if and only if x appears as a key in f xs.
| - **Rules out:** Dropping input strings, inventing extra keys, or constant/length-only functions.
| - **Still allows:** Any key list containing the exact distinct set of strings in xs.
| - **Freedom O5 leaves:** Order and ordinals fixed by the companion properties.
| 
| ### assigns contiguous 1-based identifiers
| 
| ```lean
| fun (f : List.{0} String → List.{0} (Prod.{0, 0} String Nat)) => ∀ (xs : List.{0} String), RxDBVerifySpecification.Spec.ContiguousIdsStr (f xs)
| ```
| 
| - **Requires:** For every input list xs, the second components (assigned ordinals) of f xs equal [1, 2, ..., (f xs).length].
| - **Rules out:** 0-based IDs, skipped ordinals, or non-sequential numbering.
| - **Still allows:** Contiguous 1-based ordinals matching the sorted key positions.
| - **Freedom O5 leaves:** Combined with the other two properties, uniquely fixes f xs for every xs.
| 
| ## Vocabulary
| 
| ### KeysSortedStr, a predicate over `List.{0} (Prod.{0, 0} String Nat)`
| 
| ```lean
| RxDBVerifySpecification.Spec.KeysSortedStr
| ```
| 
| - **Requires:** KeysSortedStr ps holds iff ps.map Prod.fst is pairwise strictly ascending under String.<.
| - **Rules out:** Out-of-order or duplicated string keys.
| - **Still allows:** Strictly ascending string keys.
| - **Freedom O5 leaves:** Uniquely orders any finite set of strings.
| 
| ### ExactKeysStr, a predicate over `Prod.{0, 0} (List.{0} String) (List.{0} (Prod.{0, 0} String Nat))`
| 
| ```lean
| fun (p : Prod.{0, 0} (List.{0} String) (List.{0} (Prod.{0, 0} String Nat))) => RxDBVerifySpecification.Spec.ExactKeysStr (@Prod.fst.{0, 0} (List.{0} String) (List.{0} (Prod.{0, 0} String Nat)) p) (@Prod.snd.{0, 0} (List.{0} String) (List.{0} (Prod.{0, 0} String Nat)) p)
| ```
| 
| - **Requires:** ExactKeysStr xs ps holds iff ∀ x, x ∈ xs ↔ x ∈ ps.map Prod.fst.
| - **Rules out:** Missing or extra keys.
| - **Still allows:** Any deduplicated representation of the set of keys in xs.
| - **Freedom O5 leaves:** Fixes key membership.
| 
| ### ContiguousIdsStr, a predicate over `List.{0} (Prod.{0, 0} String Nat)`
| 
| ```lean
| RxDBVerifySpecification.Spec.ContiguousIdsStr
| ```
| 
| - **Requires:** ContiguousIdsStr ps holds iff ps.map Prod.snd = List.range' 1 ps.length.
| - **Rules out:** Any numbering other than 1..ps.length.
| - **Still allows:** Contiguous 1-based ordinal numbering.
| - **Freedom O5 leaves:** Fixes the ordinal column once key order is fixed.
| 
| ## Consequences
| 
| ### preserves_strict_string_order, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : List.{0} String → List.{0} (Prod.{0, 0} String Nat)) => ∀ (xs : List.{0} String), ∀ (a : String), ∀ (b : String), ∀ (ia : Nat), ∀ (ib : Nat), @Membership.mem.{0, 0} (Prod.{0, 0} String Nat) (List.{0} (Prod.{0, 0} String Nat)) (@List.instMembership.{0} (Prod.{0, 0} String Nat)) (f xs) (@Prod.mk.{0, 0} String Nat a ia) → @Membership.mem.{0, 0} (Prod.{0, 0} String Nat) (List.{0} (Prod.{0, 0} String Nat)) (@List.instMembership.{0} (Prod.{0, 0} String Nat)) (f xs) (@Prod.mk.{0, 0} String Nat b ib) → Iff (@LT.lt.{0} Nat instLTNat ia ib) (@LT.lt.{0} String String.instLT a b)
| ```
| 
| - **Requires:** For every input list xs and any two entries (a, ia) and (b, ib) in f xs, ia < ib holds iff a < b in ordinal string order.
| - **Rules out:** Ordinal assignments that invert or collapse tie-break document ID ordering.
| - **Still allows:** Using compressed integer IDs directly in TLA+ checkpoint tie-breaking.
| - **Freedom O5 leaves:** Unique order-preserving 1-based compression.
| 
| ## Definitions the record's meaning reaches
| 
| These are not statements of the record: each is a declaration that a statement above depends on, or that says what it is for a subject to meet the record and for a consequence to hold of it as shown, with everything those depend on in turn. Each is printed in full: its type, a definition's value, or for a definition by structural or well-founded recursion the equation that determines it, and an inductive type's constructors, which for a structure are its fields; a theorem's proof and an opaque constant's value are not, since no term that uses them depends on more than their types. Their plain words are those of the statements that use them.
| 
| ### LeanIntent.Shape
| 
| An inductive type. It has the universe parameter u. Its type:
| 
| ```lean
| Type u → Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 1 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Shape.value
| 
| ```lean
| ∀ (W : Type u), LeanIntent.Shape.{u} W
| ```
| 
| #### LeanIntent.Shape.function
| 
| ```lean
| ∀ (A : Type u), ∀ (B : A → Type u), LeanIntent.Shape.{u} (∀ (x : A), B x)
| ```
| 
| #### LeanIntent.Shape.step
| 
| ```lean
| ∀ (S : Type u), LeanIntent.Shape.{u} (S → S)
| ```
| 
| #### LeanIntent.Shape.stepOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), LeanIntent.Shape.{u} (S → I → S)
| ```
| 
| #### LeanIntent.Shape.action
| 
| ```lean
| ∀ (S : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.actionOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → I → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.bundle
| 
| ```lean
| ∀ {W : Type u}, ∀ {D : Type u}, ∀ (data : W → D), ∀ (first : LeanIntent.Member.{u} W), ∀ (rest : List.{u + 1} (LeanIntent.Member.{u} W)), LeanIntent.Shape.{u} W
| ```
| 
| ### LeanIntent.Member
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Member.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (In : Type u), ∀ (Out : Type u), ∀ (get : W → In → Out), LeanIntent.Member.{u} W
| ```
| 
| ### RxDBVerifySpecification.Spec.KeysSortedStr
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (ps : List.{0} (Prod.{0, 0} String Nat)), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (ps : List.{0} (Prod.{0, 0} String Nat)) => @List.Pairwise.{0} String (fun (x1 : String) => fun (x2 : String) => @LT.lt.{0} String String.instLT x1 x2) (@List.map.{0, 0} (Prod.{0, 0} String Nat) String (@Prod.fst.{0, 0} String Nat) ps)
| ```
| 
| ### RxDBVerifySpecification.Spec.ExactKeysStr
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (xs : List.{0} String), ∀ (ps : List.{0} (Prod.{0, 0} String Nat)), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (xs : List.{0} String) => fun (ps : List.{0} (Prod.{0, 0} String Nat)) => ∀ (x : String), Iff (@Membership.mem.{0, 0} String (List.{0} String) (@List.instMembership.{0} String) xs x) (@Membership.mem.{0, 0} String (List.{0} String) (@List.instMembership.{0} String) (@List.map.{0, 0} (Prod.{0, 0} String Nat) String (@Prod.fst.{0, 0} String Nat) ps) x)
| ```
| 
| ### RxDBVerifySpecification.Spec.ContiguousIdsStr
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (ps : List.{0} (Prod.{0, 0} String Nat)), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (ps : List.{0} (Prod.{0, 0} String Nat)) => @Eq.{1} (List.{0} Nat) (@List.map.{0, 0} (Prod.{0, 0} String Nat) Nat (@Prod.snd.{0, 0} String Nat) ps) (List.range' (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) (@List.length.{0} (Prod.{0, 0} String Nat) ps) (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))))
| ```
| 
| ### LeanIntent.IntentRecord.Meets
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => And (@LeanIntent.IntentRecord.Dom.{u} W r w) (@LeanIntent.IntentRecord.Props.{u} W r w)
| ```
| 
| ### LeanIntent.IntentRecord
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.IntentRecord.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (shape : LeanIntent.Shape.{u} W), ∀ (dom : List.{u} (LeanIntent.Clause.{u} W)), ∀ (props : List.{u} (LeanIntent.Clause.{u} W)), ∀ (vocab : List.{u + 1} LeanIntent.Pred.{u}), LeanIntent.IntentRecord.{u} W
| ```
| 
| ### LeanIntent.Clause
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Clause.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (holds : W → Prop), LeanIntent.Clause.{u} W
| ```
| 
| ### LeanIntent.Pred
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Pred.mk
| 
| ```lean
| ∀ (name : String), ∀ (Arg : Type u), ∀ (holds : Arg → Prop), LeanIntent.Pred.{u}
| ```
| 
| ### LeanIntent.IntentRecord.Dom
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (d : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.dom.{u} W r) d → @LeanIntent.Clause.holds.{u} W d w
| ```
| 
| ### LeanIntent.IntentRecord.dom
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Clause.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Clause's constructor, of its argument number 2, a value of LeanIntent.Clause. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Clause.{u} W), W → Prop
| ```
| 
| ### LeanIntent.IntentRecord.Props
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (p : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.props.{u} W r) p → @LeanIntent.Clause.holds.{u} W p w
| ```
| 
| ### LeanIntent.IntentRecord.props
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Consequence.HoldsOf
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (c : LeanIntent.Consequence.{u} W), ∀ (r : LeanIntent.IntentRecord.{u} W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (c : LeanIntent.Consequence.{u} W) => fun (r : LeanIntent.IntentRecord.{u} W) => LeanIntent.Consequence.HoldsOf.match_1.{1} (fun (x : LeanIntent.Consequence.Kind) => Prop) (@LeanIntent.Consequence.kind.{u} W c) (fun («_» : Unit) => ∀ (w : W), @LeanIntent.IntentRecord.Meets.{u} W r w → @LeanIntent.Consequence.holds.{u} W c w) (fun («_» : Unit) => @LeanIntent.HasInstance.{u + 1} W (fun (w : W) => And (@LeanIntent.IntentRecord.Meets.{u} W r w) (@LeanIntent.Consequence.holds.{u} W c w)))
| ```
| 
| ### LeanIntent.Consequence
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (kind : LeanIntent.Consequence.Kind), ∀ (holds : W → Prop), LeanIntent.Consequence.{u} W
| ```
| 
| ### LeanIntent.Consequence.Kind
| 
| An inductive type. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.Kind.entailment
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| #### LeanIntent.Consequence.Kind.possibility
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.HoldsOf.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : LeanIntent.Consequence.Kind → Sort u_1), ∀ (x : LeanIntent.Consequence.Kind), ∀ (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment), ∀ (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : LeanIntent.Consequence.Kind → Sort u_1) => fun (x : LeanIntent.Consequence.Kind) => fun (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment) => fun (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.casesOn.{u_1} (fun (x_1 : LeanIntent.Consequence.Kind) => motive x_1) x (h_1 Unit.unit) (h_2 Unit.unit)
| ```
| 
| ### LeanIntent.Consequence.Kind.casesOn
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u}, ∀ (t : LeanIntent.Consequence.Kind), ∀ (entailment : motive LeanIntent.Consequence.Kind.entailment), ∀ (possibility : motive LeanIntent.Consequence.Kind.possibility), motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u} => fun (t : LeanIntent.Consequence.Kind) => fun (entailment : motive LeanIntent.Consequence.Kind.entailment) => fun (possibility : motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.rec.{u} motive entailment possibility t
| ```
| 
| ### LeanIntent.Consequence.kind
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), W → Prop
| ```
| 
| ### LeanIntent.HasInstance
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ {α : Sort u_1}, ∀ (P : α → Prop), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {α : Sort u_1} => fun (P : α → Prop) => @Exists.{u_1} α (fun (a : α) => P a)
| ```
| 
| ## Lean's own libraries
| 
| The declarations of Lean's own libraries (Init, Std, Lean and Lake) are not printed: they are those of Lean 4.36.0, commit 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9, which made this text. A declaration is counted as Lean's own when Lean found the module that declares it in that release's library directory.
| 
consequence the record's plain restatement
shown as entailment
predicate 1
| the record, as its revision prints it
verdict confirmed
"##

@[expose] def tickCompressRestatementAnswer : String := r##"lean-intent statement 1
kind answer
project rxdb-verify
id confirm-tick-restatement-1
date 2026-12-15
words 1
| proceed per your recommendations. and yes i confirm.
by richard
as owner
record RxDBVerifySpecification.Records.tickCompressRecord
revision 446
| # The intent record RxDBVerifySpecification.Records.tickCompressRecord
| 
| Each statement is printed exactly: as Lean syntax that Lean elaborates back to the term its kernel checks, binder names and metadata aside, from the root namespace with nothing opened. The plain words after it are written by a model and are trusted, not proved.
| 
| ## Shape
| 
| ### The subject
| 
| ```lean
| LeanIntent.Shape.function.{0} (List.{0} Nat) (fun (a : List.{0} Nat) => List.{0} (Prod.{0, 0} Nat Nat))
| ```
| 
| - **Requires:** A pure total function mapping List Nat to List (Nat × Nat).
| - **Rules out:** Partial, effectful, or non-function subjects.
| - **Still allows:** Any total function satisfying all three tick-compression properties.
| - **Freedom O5 leaves:** Unique function up to extensional equality (O5 .eq).
| 
| ## Domain hypotheses
| 
| None.
| 
| ## Properties
| 
| ### keys are strictly ascending in numeric tick order
| 
| ```lean
| fun (f : List.{0} Nat → List.{0} (Prod.{0, 0} Nat Nat)) => ∀ (xs : List.{0} Nat), RxDBVerifySpecification.Spec.KeysSortedNat (f xs)
| ```
| 
| - **Requires:** For every input list xs, the first components (ticks) of f xs are strictly ascending under Nat.<.
| - **Rules out:** Unsorted outputs or duplicate tick keys.
| - **Still allows:** Strictly increasing deduplicated tick lists.
| - **Freedom O5 leaves:** Combined with ExactKeysNat and ContiguousIdsNat, leaves zero freedom (O5 .eq).
| 
| ### preserves the exact set of distinct input ticks
| 
| ```lean
| fun (f : List.{0} Nat → List.{0} (Prod.{0, 0} Nat Nat)) => ∀ (xs : List.{0} Nat), RxDBVerifySpecification.Spec.ExactKeysNat xs (f xs)
| ```
| 
| - **Requires:** For every input list xs and every tick x, x belongs to xs iff x appears as a key in f xs.
| - **Rules out:** Dropping ticks, inventing extra ticks, or constant/length-only functions.
| - **Still allows:** Any key list containing the exact distinct set of ticks in xs.
| - **Freedom O5 leaves:** Order and ordinals fixed by the companion properties.
| 
| ### assigns contiguous 1-based identifiers
| 
| ```lean
| fun (f : List.{0} Nat → List.{0} (Prod.{0, 0} Nat Nat)) => ∀ (xs : List.{0} Nat), RxDBVerifySpecification.Spec.ContiguousIdsNat (f xs)
| ```
| 
| - **Requires:** For every input list xs, the second components (assigned ordinals) of f xs equal [1, 2, ..., (f xs).length].
| - **Rules out:** 0-based IDs, skipped ordinals, or non-sequential numbering.
| - **Still allows:** Contiguous 1-based ordinals matching the sorted tick positions.
| - **Freedom O5 leaves:** Combined with the other two properties, uniquely fixes f xs for every xs.
| 
| ## Vocabulary
| 
| ### KeysSortedNat, a predicate over `List.{0} (Prod.{0, 0} Nat Nat)`
| 
| ```lean
| RxDBVerifySpecification.Spec.KeysSortedNat
| ```
| 
| - **Requires:** KeysSortedNat ps holds iff ps.map Prod.fst is pairwise strictly ascending under Nat.<.
| - **Rules out:** Out-of-order or duplicated tick keys.
| - **Still allows:** Strictly ascending tick keys.
| - **Freedom O5 leaves:** Uniquely orders any finite set of natural numbers.
| 
| ### ExactKeysNat, a predicate over `Prod.{0, 0} (List.{0} Nat) (List.{0} (Prod.{0, 0} Nat Nat))`
| 
| ```lean
| fun (p : Prod.{0, 0} (List.{0} Nat) (List.{0} (Prod.{0, 0} Nat Nat))) => RxDBVerifySpecification.Spec.ExactKeysNat (@Prod.fst.{0, 0} (List.{0} Nat) (List.{0} (Prod.{0, 0} Nat Nat)) p) (@Prod.snd.{0, 0} (List.{0} Nat) (List.{0} (Prod.{0, 0} Nat Nat)) p)
| ```
| 
| - **Requires:** ExactKeysNat xs ps holds iff ∀ x, x ∈ xs ↔ x ∈ ps.map Prod.fst.
| - **Rules out:** Missing or extra tick keys.
| - **Still allows:** Any deduplicated representation of the set of ticks in xs.
| - **Freedom O5 leaves:** Fixes tick membership.
| 
| ### ContiguousIdsNat, a predicate over `List.{0} (Prod.{0, 0} Nat Nat)`
| 
| ```lean
| RxDBVerifySpecification.Spec.ContiguousIdsNat
| ```
| 
| - **Requires:** ContiguousIdsNat ps holds iff ps.map Prod.snd = List.range' 1 ps.length.
| - **Rules out:** Any numbering other than 1..ps.length.
| - **Still allows:** Contiguous 1-based ordinal numbering.
| - **Freedom O5 leaves:** Fixes the ordinal column once tick order is fixed.
| 
| ## Consequences
| 
| ### preserves_strict_tick_order, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : List.{0} Nat → List.{0} (Prod.{0, 0} Nat Nat)) => ∀ (xs : List.{0} Nat), ∀ (a : Nat), ∀ (b : Nat), ∀ (ia : Nat), ∀ (ib : Nat), @Membership.mem.{0, 0} (Prod.{0, 0} Nat Nat) (List.{0} (Prod.{0, 0} Nat Nat)) (@List.instMembership.{0} (Prod.{0, 0} Nat Nat)) (f xs) (@Prod.mk.{0, 0} Nat Nat a ia) → @Membership.mem.{0, 0} (Prod.{0, 0} Nat Nat) (List.{0} (Prod.{0, 0} Nat Nat)) (@List.instMembership.{0} (Prod.{0, 0} Nat Nat)) (f xs) (@Prod.mk.{0, 0} Nat Nat b ib) → Iff (@LT.lt.{0} Nat instLTNat ia ib) (@LT.lt.{0} Nat instLTNat a b)
| ```
| 
| - **Requires:** For every input list xs and any two entries (a, ia) and (b, ib) in f xs, ia < ib holds iff a < b.
| - **Rules out:** Ordinal assignments that invert or collapse UTC timestamp ordering.
| - **Still allows:** Using compressed integer timestamps directly in TLA+ checkpoint monotonicity checks.
| - **Freedom O5 leaves:** Unique order-preserving 1-based compression.
| 
| ## Definitions the record's meaning reaches
| 
| These are not statements of the record: each is a declaration that a statement above depends on, or that says what it is for a subject to meet the record and for a consequence to hold of it as shown, with everything those depend on in turn. Each is printed in full: its type, a definition's value, or for a definition by structural or well-founded recursion the equation that determines it, and an inductive type's constructors, which for a structure are its fields; a theorem's proof and an opaque constant's value are not, since no term that uses them depends on more than their types. Their plain words are those of the statements that use them.
| 
| ### LeanIntent.Shape
| 
| An inductive type. It has the universe parameter u. Its type:
| 
| ```lean
| Type u → Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 1 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Shape.value
| 
| ```lean
| ∀ (W : Type u), LeanIntent.Shape.{u} W
| ```
| 
| #### LeanIntent.Shape.function
| 
| ```lean
| ∀ (A : Type u), ∀ (B : A → Type u), LeanIntent.Shape.{u} (∀ (x : A), B x)
| ```
| 
| #### LeanIntent.Shape.step
| 
| ```lean
| ∀ (S : Type u), LeanIntent.Shape.{u} (S → S)
| ```
| 
| #### LeanIntent.Shape.stepOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), LeanIntent.Shape.{u} (S → I → S)
| ```
| 
| #### LeanIntent.Shape.action
| 
| ```lean
| ∀ (S : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.actionOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → I → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.bundle
| 
| ```lean
| ∀ {W : Type u}, ∀ {D : Type u}, ∀ (data : W → D), ∀ (first : LeanIntent.Member.{u} W), ∀ (rest : List.{u + 1} (LeanIntent.Member.{u} W)), LeanIntent.Shape.{u} W
| ```
| 
| ### LeanIntent.Member
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Member.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (In : Type u), ∀ (Out : Type u), ∀ (get : W → In → Out), LeanIntent.Member.{u} W
| ```
| 
| ### RxDBVerifySpecification.Spec.KeysSortedNat
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (ps : List.{0} (Prod.{0, 0} Nat Nat)), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (ps : List.{0} (Prod.{0, 0} Nat Nat)) => @List.Pairwise.{0} Nat (fun (x1 : Nat) => fun (x2 : Nat) => @LT.lt.{0} Nat instLTNat x1 x2) (@List.map.{0, 0} (Prod.{0, 0} Nat Nat) Nat (@Prod.fst.{0, 0} Nat Nat) ps)
| ```
| 
| ### RxDBVerifySpecification.Spec.ExactKeysNat
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (xs : List.{0} Nat), ∀ (ps : List.{0} (Prod.{0, 0} Nat Nat)), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (xs : List.{0} Nat) => fun (ps : List.{0} (Prod.{0, 0} Nat Nat)) => ∀ (x : Nat), Iff (@Membership.mem.{0, 0} Nat (List.{0} Nat) (@List.instMembership.{0} Nat) xs x) (@Membership.mem.{0, 0} Nat (List.{0} Nat) (@List.instMembership.{0} Nat) (@List.map.{0, 0} (Prod.{0, 0} Nat Nat) Nat (@Prod.fst.{0, 0} Nat Nat) ps) x)
| ```
| 
| ### RxDBVerifySpecification.Spec.ContiguousIdsNat
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (ps : List.{0} (Prod.{0, 0} Nat Nat)), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (ps : List.{0} (Prod.{0, 0} Nat Nat)) => @Eq.{1} (List.{0} Nat) (@List.map.{0, 0} (Prod.{0, 0} Nat Nat) Nat (@Prod.snd.{0, 0} Nat Nat) ps) (List.range' (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))) (@List.length.{0} (Prod.{0, 0} Nat Nat) ps) (@OfNat.ofNat.{0} Nat (nat_lit 1) (instOfNatNat (nat_lit 1))))
| ```
| 
| ### LeanIntent.IntentRecord.Meets
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => And (@LeanIntent.IntentRecord.Dom.{u} W r w) (@LeanIntent.IntentRecord.Props.{u} W r w)
| ```
| 
| ### LeanIntent.IntentRecord
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.IntentRecord.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (shape : LeanIntent.Shape.{u} W), ∀ (dom : List.{u} (LeanIntent.Clause.{u} W)), ∀ (props : List.{u} (LeanIntent.Clause.{u} W)), ∀ (vocab : List.{u + 1} LeanIntent.Pred.{u}), LeanIntent.IntentRecord.{u} W
| ```
| 
| ### LeanIntent.Clause
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Clause.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (holds : W → Prop), LeanIntent.Clause.{u} W
| ```
| 
| ### LeanIntent.Pred
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Pred.mk
| 
| ```lean
| ∀ (name : String), ∀ (Arg : Type u), ∀ (holds : Arg → Prop), LeanIntent.Pred.{u}
| ```
| 
| ### LeanIntent.IntentRecord.Dom
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (d : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.dom.{u} W r) d → @LeanIntent.Clause.holds.{u} W d w
| ```
| 
| ### LeanIntent.IntentRecord.dom
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Clause.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Clause's constructor, of its argument number 2, a value of LeanIntent.Clause. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Clause.{u} W), W → Prop
| ```
| 
| ### LeanIntent.IntentRecord.Props
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (p : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.props.{u} W r) p → @LeanIntent.Clause.holds.{u} W p w
| ```
| 
| ### LeanIntent.IntentRecord.props
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Consequence.HoldsOf
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (c : LeanIntent.Consequence.{u} W), ∀ (r : LeanIntent.IntentRecord.{u} W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (c : LeanIntent.Consequence.{u} W) => fun (r : LeanIntent.IntentRecord.{u} W) => LeanIntent.Consequence.HoldsOf.match_1.{1} (fun (x : LeanIntent.Consequence.Kind) => Prop) (@LeanIntent.Consequence.kind.{u} W c) (fun («_» : Unit) => ∀ (w : W), @LeanIntent.IntentRecord.Meets.{u} W r w → @LeanIntent.Consequence.holds.{u} W c w) (fun («_» : Unit) => @LeanIntent.HasInstance.{u + 1} W (fun (w : W) => And (@LeanIntent.IntentRecord.Meets.{u} W r w) (@LeanIntent.Consequence.holds.{u} W c w)))
| ```
| 
| ### LeanIntent.Consequence
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (kind : LeanIntent.Consequence.Kind), ∀ (holds : W → Prop), LeanIntent.Consequence.{u} W
| ```
| 
| ### LeanIntent.Consequence.Kind
| 
| An inductive type. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.Kind.entailment
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| #### LeanIntent.Consequence.Kind.possibility
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.HoldsOf.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : LeanIntent.Consequence.Kind → Sort u_1), ∀ (x : LeanIntent.Consequence.Kind), ∀ (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment), ∀ (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : LeanIntent.Consequence.Kind → Sort u_1) => fun (x : LeanIntent.Consequence.Kind) => fun (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment) => fun (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.casesOn.{u_1} (fun (x_1 : LeanIntent.Consequence.Kind) => motive x_1) x (h_1 Unit.unit) (h_2 Unit.unit)
| ```
| 
| ### LeanIntent.Consequence.Kind.casesOn
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u}, ∀ (t : LeanIntent.Consequence.Kind), ∀ (entailment : motive LeanIntent.Consequence.Kind.entailment), ∀ (possibility : motive LeanIntent.Consequence.Kind.possibility), motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u} => fun (t : LeanIntent.Consequence.Kind) => fun (entailment : motive LeanIntent.Consequence.Kind.entailment) => fun (possibility : motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.rec.{u} motive entailment possibility t
| ```
| 
| ### LeanIntent.Consequence.kind
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), W → Prop
| ```
| 
| ### LeanIntent.HasInstance
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ {α : Sort u_1}, ∀ (P : α → Prop), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {α : Sort u_1} => fun (P : α → Prop) => @Exists.{u_1} α (fun (a : α) => P a)
| ```
| 
| ## Lean's own libraries
| 
| The declarations of Lean's own libraries (Init, Std, Lean and Lake) are not printed: they are those of Lean 4.36.0, commit 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9, which made this text. A declaration is counted as Lean's own when Lean found the module that declares it in that release's library directory.
| 
consequence the record's plain restatement
shown as entailment
predicate 1
| the record, as its revision prints it
verdict confirmed
"##

@[expose] def assumedVersionRestatementAnswer : String := r##"lean-intent statement 1
kind answer
project rxdb-verify
id confirm-assumed-restatement-1
date 2026-12-15
words 1
| proceed per your recommendations. and yes i confirm.
by richard
as owner
record RxDBVerifySpecification.Records.assumedVersionRecord
revision 427
| # The intent record RxDBVerifySpecification.Records.assumedVersionRecord
| 
| Each statement is printed exactly: as Lean syntax that Lean elaborates back to the term its kernel checks, binder names and metadata aside, from the root namespace with nothing opened. The plain words after it are written by a model and are trusted, not proved.
| 
| ## Shape
| 
| ### The subject
| 
| ```lean
| LeanIntent.Shape.function.{0} (List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) (fun (a : List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) => Nat → Nat → Bool → Nat → Nat)
| ```
| 
| - **Requires:** A pure total function mapping chronological document history (value, rawTicks, isDeleted, version), assumed value, assumed rawTicks, assumed isDeleted, and mismatchVer to resolved version Nat.
| - **Rules out:** Partial, effectful, or non-function subjects.
| - **Still allows:** Any total function matching AssumedVersionSpec on every input.
| - **Freedom O5 leaves:** Unique function up to extensional equality (O5 .eq).
| 
| ## Domain hypotheses
| 
| None.
| 
| ## Properties
| 
| ### resolves exact 7-digit tick matches first, falls back to ms-aligned buckets only when ticks mod 10000 = 0, else mismatchVer
| 
| ```lean
| fun (f : List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) → Nat → Nat → Bool → Nat → Nat) => ∀ (h : List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))), ∀ (v : Nat), ∀ (t : Nat), ∀ (d : Bool), ∀ (m : Nat), RxDBVerifySpecification.Spec.AssumedVersionSpec h v t d m (f h v t d m)
| ```
| 
| - **Requires:** For every history, aVal, aRawTicks, aIsDel, and mismatchVer: if history contains any entry with exact (aVal, aRawTicks, aIsDel), return the version of the most recent such entry; otherwise, if aRawTicks % 10000 = 0 and history contains any entry matching (aVal, rawTicks / 10000 = aRawTicks / 10000, aIsDel), return the version of the most recent such entry; otherwise return mismatchVer.
| - **Rules out:** Returning oldest instead of newest match, applying millisecond fallback when an exact match exists, applying millisecond fallback on sub-millisecond ticks (aRawTicks % 10000 ≠ 0), or ignoring any parameter.
| - **Still allows:** Only the unique total resolution function defined by AssumedVersionSpec.
| - **Freedom O5 leaves:** None: two functions meeting this record are extensionally equal (O5 .eq).
| 
| ## Vocabulary
| 
| ### AssumedVersionSpec, a predicate over `Prod.{0, 0} (List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat))))`
| 
| ```lean
| fun (p : Prod.{0, 0} (List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat))))) => RxDBVerifySpecification.Spec.AssumedVersionSpec (@Prod.fst.{0, 0} (List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat)))) p) (@Prod.fst.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat))) (@Prod.snd.{0, 0} (List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat)))) p)) (@Prod.fst.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat)) (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat))) (@Prod.snd.{0, 0} (List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat)))) p))) (@Prod.fst.{0, 0} Bool (Prod.{0, 0} Nat Nat) (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat)) (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat))) (@Prod.snd.{0, 0} (List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat)))) p)))) (@Prod.fst.{0, 0} Nat Nat (@Prod.snd.{0, 0} Bool (Prod.{0, 0} Nat Nat) (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat)) (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat))) (@Prod.snd.{0, 0} (List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat)))) p))))) (@Prod.snd.{0, 0} Nat Nat (@Prod.snd.{0, 0} Bool (Prod.{0, 0} Nat Nat) (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat)) (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat))) (@Prod.snd.{0, 0} (List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool (Prod.{0, 0} Nat Nat)))) p)))))
| ```
| 
| - **Requires:** AssumedVersionSpec history aVal aRawTicks aIsDel mismatchVer out fixes out to exact latest match, else ms-aligned latest match iff aRawTicks % 10000 = 0, else mismatchVer.
| - **Rules out:** Any deviation from exact-first, ms-aligned-only fallback, or mismatchVer sentinel.
| - **Still allows:** Exact deterministic version attribution for push conflict checks.
| - **Freedom O5 leaves:** Uniquely determines out for every input tuple (assumedVersionSpec_unique).
| 
| ## Consequences
| 
| ### exact_match_takes_priority_over_ms_fallback, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) → Nat → Nat → Bool → Nat → Nat) => ∀ (h : List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))), ∀ (v : Nat), ∀ (t : Nat), ∀ (d : Bool), ∀ (m : Nat), ∀ (e : Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))), @Eq.{1} (Option.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) (@List.find?.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) (RxDBVerifySpecification.Spec.exactHistoryMatch v t d) (@List.reverse.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) h)) (@Option.some.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) e) → @Eq.{1} Nat (f h v t d m) (@Prod.snd.{0, 0} Bool Nat (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Bool Nat) (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)) e)))
| ```
| 
| - **Requires:** Whenever history contains a latest exact match e for (v, t, d), every function meeting the record returns e's version.
| - **Rules out:** Millisecond-bucket fallback shadowing an exact 7-digit tick match.
| - **Still allows:** Deterministic exact-tick version lookup.
| - **Freedom O5 leaves:** Uniquely fixed to e.2.2.2.
| 
| ### subms_ticks_never_use_ms_fallback, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) → Nat → Nat → Bool → Nat → Nat) => ∀ (h : List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))), ∀ (v : Nat), ∀ (t : Nat), ∀ (d : Bool), ∀ (m : Nat), @Eq.{1} (Option.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) (@List.find?.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) (RxDBVerifySpecification.Spec.exactHistoryMatch v t d) (@List.reverse.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) h)) (@Option.none.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) → @Ne.{1} Nat (@HMod.hMod.{0, 0, 0} Nat Nat Nat (@instHMod.{0} Nat Nat.instMod) t (@OfNat.ofNat.{0} Nat (nat_lit 10000) (instOfNatNat (nat_lit 10000)))) (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0))) → @Eq.{1} Nat (f h v t d m) m
| ```
| 
| - **Requires:** Whenever no exact match exists and t is not millisecond-aligned (t % 10000 ≠ 0), every function meeting the record returns mismatchVer m.
| - **Rules out:** Sub-millisecond assumed timestamps colliding with another version in the same millisecond bucket.
| - **Still allows:** Millisecond fallback strictly for millisecond-aligned (JS Date / 3-digit) assumed timestamps.
| - **Freedom O5 leaves:** Uniquely fixed to mismatchVer m.
| 
| ## Definitions the record's meaning reaches
| 
| These are not statements of the record: each is a declaration that a statement above depends on, or that says what it is for a subject to meet the record and for a consequence to hold of it as shown, with everything those depend on in turn. Each is printed in full: its type, a definition's value, or for a definition by structural or well-founded recursion the equation that determines it, and an inductive type's constructors, which for a structure are its fields; a theorem's proof and an opaque constant's value are not, since no term that uses them depends on more than their types. Their plain words are those of the statements that use them.
| 
| ### LeanIntent.Shape
| 
| An inductive type. It has the universe parameter u. Its type:
| 
| ```lean
| Type u → Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 1 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Shape.value
| 
| ```lean
| ∀ (W : Type u), LeanIntent.Shape.{u} W
| ```
| 
| #### LeanIntent.Shape.function
| 
| ```lean
| ∀ (A : Type u), ∀ (B : A → Type u), LeanIntent.Shape.{u} (∀ (x : A), B x)
| ```
| 
| #### LeanIntent.Shape.step
| 
| ```lean
| ∀ (S : Type u), LeanIntent.Shape.{u} (S → S)
| ```
| 
| #### LeanIntent.Shape.stepOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), LeanIntent.Shape.{u} (S → I → S)
| ```
| 
| #### LeanIntent.Shape.action
| 
| ```lean
| ∀ (S : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.actionOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → I → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.bundle
| 
| ```lean
| ∀ {W : Type u}, ∀ {D : Type u}, ∀ (data : W → D), ∀ (first : LeanIntent.Member.{u} W), ∀ (rest : List.{u + 1} (LeanIntent.Member.{u} W)), LeanIntent.Shape.{u} W
| ```
| 
| ### LeanIntent.Member
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Member.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (In : Type u), ∀ (Out : Type u), ∀ (get : W → In → Out), LeanIntent.Member.{u} W
| ```
| 
| ### RxDBVerifySpecification.Spec.AssumedVersionSpec
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (history : List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))), ∀ (aVal : Nat), ∀ (aRawTicks : Nat), ∀ (aIsDel : Bool), ∀ (mismatchVer : Nat), ∀ (out : Nat), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (history : List.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) => fun (aVal : Nat) => fun (aRawTicks : Nat) => fun (aIsDel : Bool) => fun (mismatchVer : Nat) => fun (out : Nat) => RxDBVerifySpecification.Spec.AssumedVersionSpec.match_1.{1} (fun (x : Option.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) => Prop) (@List.find?.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) (RxDBVerifySpecification.Spec.exactHistoryMatch aVal aRawTicks aIsDel) (@List.reverse.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) history)) (fun (e : Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) => @Eq.{1} Nat out (@Prod.snd.{0, 0} Bool Nat (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Bool Nat) (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)) e)))) (fun («_» : Unit) => @ite.{1} Prop (@Eq.{1} Nat (@HMod.hMod.{0, 0, 0} Nat Nat Nat (@instHMod.{0} Nat Nat.instMod) aRawTicks (@OfNat.ofNat.{0} Nat (nat_lit 10000) (instOfNatNat (nat_lit 10000)))) (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))) (instDecidableEqNat (@HMod.hMod.{0, 0, 0} Nat Nat Nat (@instHMod.{0} Nat Nat.instMod) aRawTicks (@OfNat.ofNat.{0} Nat (nat_lit 10000) (instOfNatNat (nat_lit 10000)))) (@OfNat.ofNat.{0} Nat (nat_lit 0) (instOfNatNat (nat_lit 0)))) (RxDBVerifySpecification.Spec.AssumedVersionSpec.match_1.{1} (fun (x : Option.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) => Prop) (@List.find?.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) (RxDBVerifySpecification.Spec.msHistoryMatch aVal aRawTicks aIsDel) (@List.reverse.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) history)) (fun (e : Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) => @Eq.{1} Nat out (@Prod.snd.{0, 0} Bool Nat (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Bool Nat) (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)) e)))) (fun (x : Unit) => @Eq.{1} Nat out mismatchVer)) (@Eq.{1} Nat out mismatchVer))
| ```
| 
| ### RxDBVerifySpecification.Spec.AssumedVersionSpec.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : Option.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) → Sort u_1), ∀ (x : Option.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))), ∀ (h_1 : ∀ (e : Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))), motive (@Option.some.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) e)), ∀ (h_2 : ∀ («_» : Unit), motive (@Option.none.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))))), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : Option.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) → Sort u_1) => fun (x : Option.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) => fun (h_1 : ∀ (e : Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))), motive (@Option.some.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) e)) => fun (h_2 : ∀ («_» : Unit), motive (@Option.none.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))))) => @Option.casesOn.{u_1, 0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) (fun (x_1 : Option.{0} (Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)))) => motive x_1) x (h_2 Unit.unit) (fun (val : Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) => h_1 val)
| ```
| 
| ### RxDBVerifySpecification.Spec.exactHistoryMatch
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (aVal : Nat), ∀ (aRawTicks : Nat), ∀ (aIsDel : Bool), ∀ (e : Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))), Bool
| ```
| 
| Its value:
| 
| ```lean
| fun (aVal : Nat) => fun (aRawTicks : Nat) => fun (aIsDel : Bool) => fun (e : Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) => Bool.and (Bool.and (@BEq.beq.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (@Prod.fst.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)) e) aVal) (@BEq.beq.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (@Prod.fst.{0, 0} Nat (Prod.{0, 0} Bool Nat) (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)) e)) aRawTicks)) (@BEq.beq.{0} Bool (@instBEqOfDecidableEq.{0} Bool instDecidableEqBool) (@Prod.fst.{0, 0} Bool Nat (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Bool Nat) (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)) e))) aIsDel)
| ```
| 
| ### RxDBVerifySpecification.Spec.msHistoryMatch
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (aVal : Nat), ∀ (aRawTicks : Nat), ∀ (aIsDel : Bool), ∀ (e : Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))), Bool
| ```
| 
| Its value:
| 
| ```lean
| fun (aVal : Nat) => fun (aRawTicks : Nat) => fun (aIsDel : Bool) => fun (e : Prod.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat))) => Bool.and (Bool.and (@BEq.beq.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (@Prod.fst.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)) e) aVal) (@BEq.beq.{0} Nat (@instBEqOfDecidableEq.{0} Nat instDecidableEqNat) (@HDiv.hDiv.{0, 0, 0} Nat Nat Nat (@instHDiv.{0} Nat Nat.instDiv) (@Prod.fst.{0, 0} Nat (Prod.{0, 0} Bool Nat) (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)) e)) (@OfNat.ofNat.{0} Nat (nat_lit 10000) (instOfNatNat (nat_lit 10000)))) (@HDiv.hDiv.{0, 0, 0} Nat Nat Nat (@instHDiv.{0} Nat Nat.instDiv) aRawTicks (@OfNat.ofNat.{0} Nat (nat_lit 10000) (instOfNatNat (nat_lit 10000)))))) (@BEq.beq.{0} Bool (@instBEqOfDecidableEq.{0} Bool instDecidableEqBool) (@Prod.fst.{0, 0} Bool Nat (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Bool Nat) (@Prod.snd.{0, 0} Nat (Prod.{0, 0} Nat (Prod.{0, 0} Bool Nat)) e))) aIsDel)
| ```
| 
| ### LeanIntent.IntentRecord.Meets
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => And (@LeanIntent.IntentRecord.Dom.{u} W r w) (@LeanIntent.IntentRecord.Props.{u} W r w)
| ```
| 
| ### LeanIntent.IntentRecord
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.IntentRecord.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (shape : LeanIntent.Shape.{u} W), ∀ (dom : List.{u} (LeanIntent.Clause.{u} W)), ∀ (props : List.{u} (LeanIntent.Clause.{u} W)), ∀ (vocab : List.{u + 1} LeanIntent.Pred.{u}), LeanIntent.IntentRecord.{u} W
| ```
| 
| ### LeanIntent.Clause
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Clause.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (holds : W → Prop), LeanIntent.Clause.{u} W
| ```
| 
| ### LeanIntent.Pred
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Pred.mk
| 
| ```lean
| ∀ (name : String), ∀ (Arg : Type u), ∀ (holds : Arg → Prop), LeanIntent.Pred.{u}
| ```
| 
| ### LeanIntent.IntentRecord.Dom
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (d : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.dom.{u} W r) d → @LeanIntent.Clause.holds.{u} W d w
| ```
| 
| ### LeanIntent.IntentRecord.dom
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Clause.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Clause's constructor, of its argument number 2, a value of LeanIntent.Clause. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Clause.{u} W), W → Prop
| ```
| 
| ### LeanIntent.IntentRecord.Props
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (p : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.props.{u} W r) p → @LeanIntent.Clause.holds.{u} W p w
| ```
| 
| ### LeanIntent.IntentRecord.props
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Consequence.HoldsOf
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (c : LeanIntent.Consequence.{u} W), ∀ (r : LeanIntent.IntentRecord.{u} W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (c : LeanIntent.Consequence.{u} W) => fun (r : LeanIntent.IntentRecord.{u} W) => LeanIntent.Consequence.HoldsOf.match_1.{1} (fun (x : LeanIntent.Consequence.Kind) => Prop) (@LeanIntent.Consequence.kind.{u} W c) (fun («_» : Unit) => ∀ (w : W), @LeanIntent.IntentRecord.Meets.{u} W r w → @LeanIntent.Consequence.holds.{u} W c w) (fun («_» : Unit) => @LeanIntent.HasInstance.{u + 1} W (fun (w : W) => And (@LeanIntent.IntentRecord.Meets.{u} W r w) (@LeanIntent.Consequence.holds.{u} W c w)))
| ```
| 
| ### LeanIntent.Consequence
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (kind : LeanIntent.Consequence.Kind), ∀ (holds : W → Prop), LeanIntent.Consequence.{u} W
| ```
| 
| ### LeanIntent.Consequence.Kind
| 
| An inductive type. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.Kind.entailment
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| #### LeanIntent.Consequence.Kind.possibility
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.HoldsOf.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : LeanIntent.Consequence.Kind → Sort u_1), ∀ (x : LeanIntent.Consequence.Kind), ∀ (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment), ∀ (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : LeanIntent.Consequence.Kind → Sort u_1) => fun (x : LeanIntent.Consequence.Kind) => fun (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment) => fun (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.casesOn.{u_1} (fun (x_1 : LeanIntent.Consequence.Kind) => motive x_1) x (h_1 Unit.unit) (h_2 Unit.unit)
| ```
| 
| ### LeanIntent.Consequence.Kind.casesOn
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u}, ∀ (t : LeanIntent.Consequence.Kind), ∀ (entailment : motive LeanIntent.Consequence.Kind.entailment), ∀ (possibility : motive LeanIntent.Consequence.Kind.possibility), motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u} => fun (t : LeanIntent.Consequence.Kind) => fun (entailment : motive LeanIntent.Consequence.Kind.entailment) => fun (possibility : motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.rec.{u} motive entailment possibility t
| ```
| 
| ### LeanIntent.Consequence.kind
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), W → Prop
| ```
| 
| ### LeanIntent.HasInstance
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ {α : Sort u_1}, ∀ (P : α → Prop), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {α : Sort u_1} => fun (P : α → Prop) => @Exists.{u_1} α (fun (a : α) => P a)
| ```
| 
| ## Lean's own libraries
| 
| The declarations of Lean's own libraries (Init, Std, Lean and Lake) are not printed: they are those of Lean 4.36.0, commit 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9, which made this text. A declaration is counted as Lean's own when Lean found the module that declares it in that release's library directory.
| 
consequence the record's plain restatement
shown as entailment
predicate 1
| the record, as its revision prints it
verdict confirmed
"##

@[expose] def tlcOutcomeRestatementAnswer : String := r##"lean-intent statement 1
kind answer
project rxdb-verify
id confirm-tlcoutcome-restatement-1
date 2026-12-15
words 1
| proceed per your recommendations. and yes i confirm.
by richard
as owner
record RxDBVerifySpecification.Records.tlcOutcomeRecord
revision 460
| # The intent record RxDBVerifySpecification.Records.tlcOutcomeRecord
| 
| Each statement is printed exactly: as Lean syntax that Lean elaborates back to the term its kernel checks, binder names and metadata aside, from the root namespace with nothing opened. The plain words after it are written by a model and are trusted, not proved.
| 
| ## Shape
| 
| ### The subject
| 
| ```lean
| LeanIntent.Shape.function.{0} (Option.{0} String) (fun (a : Option.{0} String) => Int → String → Bool)
| ```
| 
| - **Requires:** A pure total boolean evaluator mapping expectFailure : Option String, exitCode : Int, and stdout : String to Bool.
| - **Rules out:** Partial, effectful, or non-function subjects.
| - **Still allows:** Any total function matching TlcOutcomeSpec on every input.
| - **Freedom O5 leaves:** Unique function up to extensional equality (O5 .eq).
| 
| ## Domain hypotheses
| 
| None.
| 
| ## Properties
| 
| ### accepts a TLC run iff exit code and output match the exact expected pass or failure predicate
| 
| ```lean
| fun (f : Option.{0} String → Int → String → Bool) => ∀ (exp : Option.{0} String), ∀ (rc : Int), ∀ (out : String), RxDBVerifySpecification.Spec.TlcOutcomeSpec exp rc out (f exp rc out)
| ```
| 
| - **Requires:** For every expectFailure, exitCode, and stdout, f expectFailure exitCode stdout = true iff HealthyTlcOutcome holds: expectFailure = none requires exitCode = 0 and 'Model checking completed. No error has been found.'; some 'Deadlock' requires exitCode = 11 and 'Error: Deadlock reached.'; some 'TraceReachedEnd' requires exitCode = 13 and 'Error: Temporal properties were violated.'; some inv in the closed 6-invariant list requires exitCode = 12 and 'Error: Invariant <inv> is violated.'; any other failure name returns false.
| - **Rules out:** Accepting wrong TLC exit codes, missing sentinel lines, unknown invariant/failure names, or refusing valid TLC outcomes.
| - **Still allows:** Only the unique total function matching HealthyTlcOutcome at every (expectFailure, exitCode, stdout).
| - **Freedom O5 leaves:** None: two functions meeting this record are extensionally equal (O5 .eq).
| 
| ## Vocabulary
| 
| ### TlcOutcomeSpec, a predicate over `Prod.{0, 0} (Option.{0} String) (Prod.{0, 0} Int (Prod.{0, 0} String Bool))`
| 
| ```lean
| fun (p : Prod.{0, 0} (Option.{0} String) (Prod.{0, 0} Int (Prod.{0, 0} String Bool))) => RxDBVerifySpecification.Spec.TlcOutcomeSpec (@Prod.fst.{0, 0} (Option.{0} String) (Prod.{0, 0} Int (Prod.{0, 0} String Bool)) p) (@Prod.fst.{0, 0} Int (Prod.{0, 0} String Bool) (@Prod.snd.{0, 0} (Option.{0} String) (Prod.{0, 0} Int (Prod.{0, 0} String Bool)) p)) (@Prod.fst.{0, 0} String Bool (@Prod.snd.{0, 0} Int (Prod.{0, 0} String Bool) (@Prod.snd.{0, 0} (Option.{0} String) (Prod.{0, 0} Int (Prod.{0, 0} String Bool)) p))) (@Prod.snd.{0, 0} String Bool (@Prod.snd.{0, 0} Int (Prod.{0, 0} String Bool) (@Prod.snd.{0, 0} (Option.{0} String) (Prod.{0, 0} Int (Prod.{0, 0} String Bool)) p)))
| ```
| 
| - **Requires:** TlcOutcomeSpec expectFailure exitCode stdout ok holds iff ok = true ↔ HealthyTlcOutcome expectFailure exitCode stdout.
| - **Rules out:** Disagreement with HealthyTlcOutcome on any input triple.
| - **Still allows:** Exact pass/fail evaluation for both positive and negative TLC traces.
| - **Freedom O5 leaves:** Uniquely determines ok for every input triple.
| 
| ## Consequences
| 
| ### refusal_only_on_unhealthy_tlc_outcome, an entailment: every subject that meets the record satisfies it
| 
| ```lean
| fun (f : Option.{0} String → Int → String → Bool) => ∀ (exp : Option.{0} String), ∀ (rc : Int), ∀ (out : String), @Eq.{1} Bool (f exp rc out) Bool.false → Not (RxDBVerifySpecification.Healthy.HealthyTlcOutcome exp rc out)
| ```
| 
| - **Requires:** For every (exp, rc, out), whenever f returns false, HealthyTlcOutcome exp rc out does not hold.
| - **Rules out:** Extra refusals on matching TLC runs or always-false evaluators.
| - **Still allows:** Refusal strictly on mismatched exit code, missing sentinel, or unknown failure expectation.
| - **Freedom O5 leaves:** Unhealthy outcomes always return false.
| 
| ## Definitions the record's meaning reaches
| 
| These are not statements of the record: each is a declaration that a statement above depends on, or that says what it is for a subject to meet the record and for a consequence to hold of it as shown, with everything those depend on in turn. Each is printed in full: its type, a definition's value, or for a definition by structural or well-founded recursion the equation that determines it, and an inductive type's constructors, which for a structure are its fields; a theorem's proof and an opaque constant's value are not, since no term that uses them depends on more than their types. Their plain words are those of the statements that use them.
| 
| ### LeanIntent.Shape
| 
| An inductive type. It has the universe parameter u. Its type:
| 
| ```lean
| Type u → Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 1 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Shape.value
| 
| ```lean
| ∀ (W : Type u), LeanIntent.Shape.{u} W
| ```
| 
| #### LeanIntent.Shape.function
| 
| ```lean
| ∀ (A : Type u), ∀ (B : A → Type u), LeanIntent.Shape.{u} (∀ (x : A), B x)
| ```
| 
| #### LeanIntent.Shape.step
| 
| ```lean
| ∀ (S : Type u), LeanIntent.Shape.{u} (S → S)
| ```
| 
| #### LeanIntent.Shape.stepOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), LeanIntent.Shape.{u} (S → I → S)
| ```
| 
| #### LeanIntent.Shape.action
| 
| ```lean
| ∀ (S : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.actionOn
| 
| ```lean
| ∀ (S : Type u), ∀ (I : Type u), ∀ (O : Type u), LeanIntent.Shape.{u} (S → I → Prod.{u, u} O S)
| ```
| 
| #### LeanIntent.Shape.bundle
| 
| ```lean
| ∀ {W : Type u}, ∀ {D : Type u}, ∀ (data : W → D), ∀ (first : LeanIntent.Member.{u} W), ∀ (rest : List.{u + 1} (LeanIntent.Member.{u} W)), LeanIntent.Shape.{u} W
| ```
| 
| ### LeanIntent.Member
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Member.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (In : Type u), ∀ (Out : Type u), ∀ (get : W → In → Out), LeanIntent.Member.{u} W
| ```
| 
| ### RxDBVerifySpecification.Spec.TlcOutcomeSpec
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (expectFailure : Option.{0} String), ∀ (exitCode : Int), ∀ (stdout : String), ∀ (ok : Bool), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (expectFailure : Option.{0} String) => fun (exitCode : Int) => fun (stdout : String) => fun (ok : Bool) => Iff (@Eq.{1} Bool ok Bool.true) (RxDBVerifySpecification.Healthy.HealthyTlcOutcome expectFailure exitCode stdout)
| ```
| 
| ### RxDBVerifySpecification.Healthy.HealthyTlcOutcome
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (expectFailure : Option.{0} String), ∀ (exitCode : Int), ∀ (stdout : String), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (expectFailure : Option.{0} String) => fun (exitCode : Int) => fun (stdout : String) => RxDBVerifySpecification.Healthy.HealthyTlcOutcome.match_1.{1} (fun (x : Option.{0} String) => Prop) expectFailure (fun («_» : Unit) => And (@Eq.{1} Int exitCode (@OfNat.ofNat.{0} Int (nat_lit 0) (@instOfNat (nat_lit 0)))) (RxDBVerifySpecification.Healthy.HasSubstr "Model checking completed. No error has been found." stdout)) (fun («_» : Unit) => And (@Eq.{1} Int exitCode (@OfNat.ofNat.{0} Int (nat_lit 11) (@instOfNat (nat_lit 11)))) (RxDBVerifySpecification.Healthy.HasSubstr "Error: Deadlock reached." stdout)) (fun («_» : Unit) => And (@Eq.{1} Int exitCode (@OfNat.ofNat.{0} Int (nat_lit 13) (@instOfNat (nat_lit 13)))) (RxDBVerifySpecification.Healthy.HasSubstr "Error: Temporal properties were violated." stdout)) (fun (inv : String) => And (@Membership.mem.{0, 0} String (List.{0} String) (@List.instMembership.{0} String) RxDBVerifySpecification.Healthy.expectedInvariants inv) (And (@Eq.{1} Int exitCode (@OfNat.ofNat.{0} Int (nat_lit 12) (@instOfNat (nat_lit 12)))) (RxDBVerifySpecification.Healthy.HasSubstr (@HAppend.hAppend.{0, 0, 0} String String String (@instHAppendOfAppend.{0} String instAppendString) (@HAppend.hAppend.{0, 0, 0} String String String (@instHAppendOfAppend.{0} String instAppendString) "Error: Invariant " inv) " is violated.") stdout)))
| ```
| 
| ### RxDBVerifySpecification.Healthy.HealthyTlcOutcome.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : Option.{0} String → Sort u_1), ∀ (expectFailure : Option.{0} String), ∀ (h_1 : ∀ («_» : Unit), motive (@Option.none.{0} String)), ∀ (h_2 : ∀ («_» : Unit), motive (@Option.some.{0} String "Deadlock")), ∀ (h_3 : ∀ («_» : Unit), motive (@Option.some.{0} String "TraceReachedEnd")), ∀ (h_4 : ∀ (inv : String), motive (@Option.some.{0} String inv)), motive expectFailure
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : Option.{0} String → Sort u_1) => fun (expectFailure : Option.{0} String) => fun (h_1 : ∀ («_» : Unit), motive (@Option.none.{0} String)) => fun (h_2 : ∀ («_» : Unit), motive (@Option.some.{0} String "Deadlock")) => fun (h_3 : ∀ («_» : Unit), motive (@Option.some.{0} String "TraceReachedEnd")) => fun (h_4 : ∀ (inv : String), motive (@Option.some.{0} String inv)) => @Option.casesOn.{u_1, 0} String (fun (x : Option.{0} String) => motive x) expectFailure (h_1 Unit.unit) (fun (val : String) => @dite.{u_1} (motive (@Option.some.{0} String val)) (@Eq.{1} String val "Deadlock") (instDecidableEqString val "Deadlock") (@Eq.ndrec_symm.{u_1, 1} String "Deadlock" (fun (x : String) => motive (@Option.some.{0} String x)) (h_2 Unit.unit) val) (fun (x : Not (@Eq.{1} String val "Deadlock")) => @dite.{u_1} (motive (@Option.some.{0} String val)) (@Eq.{1} String val "TraceReachedEnd") (instDecidableEqString val "TraceReachedEnd") (@Eq.ndrec_symm.{u_1, 1} String "TraceReachedEnd" (fun (x_1 : String) => motive (@Option.some.{0} String x_1)) (h_3 Unit.unit) val) (fun (x_1 : Not (@Eq.{1} String val "TraceReachedEnd")) => h_4 val)))
| ```
| 
| ### RxDBVerifySpecification.Healthy.HasSubstr
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| ∀ (needle : String), ∀ (haystack : String), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun (needle : String) => fun (haystack : String) => @Eq.{1} Bool (RxDBVerifySpecification.Healthy.listContainsSub (String.toList needle) (String.toList haystack)) Bool.true
| ```
| 
| ### RxDBVerifySpecification.Healthy.listContainsSub
| 
| A definition by structural recursion. It has no universe parameter. Its type:
| 
| ```lean
| List.{0} Char → List.{0} Char → Bool
| ```
| 
| Its value is not printed: Lean compiles a definition by recursion into a term its syntax cannot write. In its place is the equation Lean proves for it, `RxDBVerifySpecification.Healthy.listContainsSub.eq_def`, which Lean's kernel checked, stating its value at every argument:
| 
| ```lean
| ∀ (x : List.{0} Char), ∀ (x_1 : List.{0} Char), @Eq.{1} Bool (RxDBVerifySpecification.Healthy.listContainsSub x x_1) (RxDBVerifySpecification.Healthy.listContainsSub.match_1.{1} (fun (x_2 : List.{0} Char) => fun (x_3 : List.{0} Char) => Bool) x x_1 (fun (x_2 : List.{0} Char) => Bool.true) (fun (head : Char) => fun (tail : List.{0} Char) => Bool.false) (fun (needle : List.{0} Char) => fun (c : Char) => fun (cs : List.{0} Char) => Bool.or (@List.isPrefixOf.{0} Char (@instBEqOfDecidableEq.{0} Char instDecidableEqChar) needle (@List.cons.{0} Char c cs)) (RxDBVerifySpecification.Healthy.listContainsSub needle cs)))
| ```
| 
| The equation determines RxDBVerifySpecification.Healthy.listContainsSub: Lean accepts a definition by structural recursion only when the right of the equation uses the values of RxDBVerifySpecification.Healthy.listContainsSub, and of any function defined together with it, only at structural subterms of the arguments it recurses on, so only one function, or family of functions defined together, satisfies their equations. RxDBVerifySpecification.Healthy.listContainsSub and its equation rest on no axiom but Lean's own.
| 
| ### RxDBVerifySpecification.Healthy.listContainsSub.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : List.{0} Char → List.{0} Char → Sort u_1), ∀ (x : List.{0} Char), ∀ (x_1 : List.{0} Char), ∀ (h_1 : ∀ (x_2 : List.{0} Char), motive (@List.nil.{0} Char) x_2), ∀ (h_2 : ∀ (head : Char), ∀ (tail : List.{0} Char), motive (@List.cons.{0} Char head tail) (@List.nil.{0} Char)), ∀ (h_3 : ∀ (needle : List.{0} Char), ∀ (c : Char), ∀ (cs : List.{0} Char), motive needle (@List.cons.{0} Char c cs)), motive x x_1
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : List.{0} Char → List.{0} Char → Sort u_1) => fun (x : List.{0} Char) => fun (x_1 : List.{0} Char) => fun (h_1 : ∀ (x_2 : List.{0} Char), motive (@List.nil.{0} Char) x_2) => fun (h_2 : ∀ (head : Char), ∀ (tail : List.{0} Char), motive (@List.cons.{0} Char head tail) (@List.nil.{0} Char)) => fun (h_3 : ∀ (needle : List.{0} Char), ∀ (c : Char), ∀ (cs : List.{0} Char), motive needle (@List.cons.{0} Char c cs)) => @List.casesOn.{u_1, 0} Char (fun (x_2 : List.{0} Char) => motive x_2 x_1) x (h_1 x_1) (fun (head : Char) => fun (tail : List.{0} Char) => @List.casesOn.{u_1, 0} Char (fun (x_2 : List.{0} Char) => motive (@List.cons.{0} Char head tail) x_2) x_1 (h_2 head tail) (fun (x_2 : Char) => fun (x_3 : List.{0} Char) => h_3 (@List.cons.{0} Char head tail) x_2 x_3))
| ```
| 
| ### RxDBVerifySpecification.Healthy.expectedInvariants
| 
| A definition. It has no universe parameter. Its type:
| 
| ```lean
| List.{0} String
| ```
| 
| Its value:
| 
| ```lean
| @List.cons.{0} String "TraceTypeOK" (@List.cons.{0} String "NoUnauthorizedDisclosure" (@List.cons.{0} String "NoPartialBatchWrite" (@List.cons.{0} String "NoLostCommittedUpdate" (@List.cons.{0} String "CheckpointMonotonicity" (@List.cons.{0} String "NoSkippedDocumentAcrossTies" (@List.nil.{0} String))))))
| ```
| 
| ### LeanIntent.IntentRecord.Meets
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => And (@LeanIntent.IntentRecord.Dom.{u} W r w) (@LeanIntent.IntentRecord.Props.{u} W r w)
| ```
| 
| ### LeanIntent.IntentRecord
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.IntentRecord.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (shape : LeanIntent.Shape.{u} W), ∀ (dom : List.{u} (LeanIntent.Clause.{u} W)), ∀ (props : List.{u} (LeanIntent.Clause.{u} W)), ∀ (vocab : List.{u + 1} LeanIntent.Pred.{u}), LeanIntent.IntentRecord.{u} W
| ```
| 
| ### LeanIntent.Clause
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Clause.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (holds : W → Prop), LeanIntent.Clause.{u} W
| ```
| 
| ### LeanIntent.Pred
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| Type (u + 1)
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Pred.mk
| 
| ```lean
| ∀ (name : String), ∀ (Arg : Type u), ∀ (holds : Arg → Prop), LeanIntent.Pred.{u}
| ```
| 
| ### LeanIntent.IntentRecord.Dom
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (d : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.dom.{u} W r) d → @LeanIntent.Clause.holds.{u} W d w
| ```
| 
| ### LeanIntent.IntentRecord.dom
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Clause.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Clause's constructor, of its argument number 2, a value of LeanIntent.Clause. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Clause.{u} W), W → Prop
| ```
| 
| ### LeanIntent.IntentRecord.Props
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (r : LeanIntent.IntentRecord.{u} W), ∀ (w : W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (r : LeanIntent.IntentRecord.{u} W) => fun (w : W) => ∀ (p : LeanIntent.Clause.{u} W), @Membership.mem.{u, u} (LeanIntent.Clause.{u} W) (List.{u} (LeanIntent.Clause.{u} W)) (@List.instMembership.{u} (LeanIntent.Clause.{u} W)) (@LeanIntent.IntentRecord.props.{u} W r) p → @LeanIntent.Clause.holds.{u} W p w
| ```
| 
| ### LeanIntent.IntentRecord.props
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.IntentRecord's constructor, of its argument number 2, a value of LeanIntent.IntentRecord. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.IntentRecord.{u} W), List.{u} (LeanIntent.Clause.{u} W)
| ```
| 
| ### LeanIntent.Consequence.HoldsOf
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (c : LeanIntent.Consequence.{u} W), ∀ (r : LeanIntent.IntentRecord.{u} W), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {W : Type u} => fun (c : LeanIntent.Consequence.{u} W) => fun (r : LeanIntent.IntentRecord.{u} W) => LeanIntent.Consequence.HoldsOf.match_1.{1} (fun (x : LeanIntent.Consequence.Kind) => Prop) (@LeanIntent.Consequence.kind.{u} W c) (fun («_» : Unit) => ∀ (w : W), @LeanIntent.IntentRecord.Meets.{u} W r w → @LeanIntent.Consequence.holds.{u} W c w) (fun («_» : Unit) => @LeanIntent.HasInstance.{u + 1} W (fun (w : W) => And (@LeanIntent.IntentRecord.Meets.{u} W r w) (@LeanIntent.Consequence.holds.{u} W c w)))
| ```
| 
| ### LeanIntent.Consequence
| 
| A structure: an inductive type with one constructor, whose arguments after its parameters are the structure's fields, in order. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ (W : Type u), Type u
| ```
| 
| Of the arguments its type takes, the first 1 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.mk
| 
| ```lean
| ∀ {W : Type u}, ∀ (name : String), ∀ (kind : LeanIntent.Consequence.Kind), ∀ (holds : W → Prop), LeanIntent.Consequence.{u} W
| ```
| 
| ### LeanIntent.Consequence.Kind
| 
| An inductive type. It has no universe parameter. Its type:
| 
| ```lean
| Type
| ```
| 
| Of the arguments its type takes, the first 0 are parameters and the other 0 indices. Its recursor is the one Lean's kernel derives from this declaration. Its constructors, in order, each with its type:
| 
| #### LeanIntent.Consequence.Kind.entailment
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| #### LeanIntent.Consequence.Kind.possibility
| 
| ```lean
| LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.HoldsOf.match_1
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ (motive : LeanIntent.Consequence.Kind → Sort u_1), ∀ (x : LeanIntent.Consequence.Kind), ∀ (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment), ∀ (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility), motive x
| ```
| 
| Its value:
| 
| ```lean
| fun (motive : LeanIntent.Consequence.Kind → Sort u_1) => fun (x : LeanIntent.Consequence.Kind) => fun (h_1 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.entailment) => fun (h_2 : ∀ («_» : Unit), motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.casesOn.{u_1} (fun (x_1 : LeanIntent.Consequence.Kind) => motive x_1) x (h_1 Unit.unit) (h_2 Unit.unit)
| ```
| 
| ### LeanIntent.Consequence.Kind.casesOn
| 
| A definition. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u}, ∀ (t : LeanIntent.Consequence.Kind), ∀ (entailment : motive LeanIntent.Consequence.Kind.entailment), ∀ (possibility : motive LeanIntent.Consequence.Kind.possibility), motive t
| ```
| 
| Its value:
| 
| ```lean
| fun {motive : ∀ (t : LeanIntent.Consequence.Kind), Sort u} => fun (t : LeanIntent.Consequence.Kind) => fun (entailment : motive LeanIntent.Consequence.Kind.entailment) => fun (possibility : motive LeanIntent.Consequence.Kind.possibility) => @LeanIntent.Consequence.Kind.rec.{u} motive entailment possibility t
| ```
| 
| ### LeanIntent.Consequence.kind
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 2, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), LeanIntent.Consequence.Kind
| ```
| 
| ### LeanIntent.Consequence.holds
| 
| A function that reads a field of a structure: its value is `fun` over its first 2 arguments and returns field number 3, counted after the parameters in the type of LeanIntent.Consequence's constructor, of its argument number 2, a value of LeanIntent.Consequence. It has the universe parameter u. Its type:
| 
| ```lean
| ∀ {W : Type u}, ∀ (self : LeanIntent.Consequence.{u} W), W → Prop
| ```
| 
| ### LeanIntent.HasInstance
| 
| A definition. It has the universe parameter u_1. Its type:
| 
| ```lean
| ∀ {α : Sort u_1}, ∀ (P : α → Prop), Prop
| ```
| 
| Its value:
| 
| ```lean
| fun {α : Sort u_1} => fun (P : α → Prop) => @Exists.{u_1} α (fun (a : α) => P a)
| ```
| 
| ## Lean's own libraries
| 
| The declarations of Lean's own libraries (Init, Std, Lean and Lake) are not printed: they are those of Lean 4.36.0, commit 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9, which made this text. A declaration is counted as Lean's own when Lean found the module that declares it in that release's library directory.
| 
consequence the record's plain restatement
shown as entailment
predicate 1
| the record, as its revision prints it
verdict confirmed
"##

@[expose] def ownersLog : OwnersLog where
  statements :=
    [ ownersDeclText
    , iso8601RestatementAnswer
    , iso8601LowerTAnswer
    , cliPathRestatementAnswer
    , cliPathRootSlashAnswer
    , tlaIdentRestatementAnswer
    , ordinalCompressRestatementAnswer
    , tickCompressRestatementAnswer
    , assumedVersionRestatementAnswer
    , tlcOutcomeRestatementAnswer
    ]

theorem ownersDeclText_parses : (Statement.parse ownersDeclText).isSome = true := by
  decide +kernel

end RxDBVerifySpecification.OwnersLog
