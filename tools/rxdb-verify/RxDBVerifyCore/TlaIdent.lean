module

public section

namespace RxDBVerifyCore.TlaIdent

@[expose] def isSafeTlaChar (c : Char) : Bool :=
  ('A' ≤ c && c ≤ 'Z') ||
  ('a' ≤ c && c ≤ 'z') ||
  ('0' ≤ c && c ≤ '9') ||
  c == '_' || c == '.' || c == ':' || c == '/' || c == '@' || c == '-'

@[expose, noinline] def isValidTlaIdent (allowEmpty : Bool) (s : String) : Bool :=
  let cs := s.toList
  (allowEmpty || !cs.isEmpty) && cs.length ≤ 128 && cs.all isSafeTlaChar

end RxDBVerifyCore.TlaIdent
