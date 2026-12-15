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

@[expose] def ownersLog : OwnersLog where
  statements := [ownersDeclText]

theorem ownersDeclText_parses : (Statement.parse ownersDeclText).isSome = true := by
  decide +kernel

end RxDBVerifySpecification.OwnersLog
