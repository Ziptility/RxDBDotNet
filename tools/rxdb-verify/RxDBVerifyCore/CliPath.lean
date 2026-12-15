module

public section

namespace RxDBVerifyCore.CliPath

@[expose] def isAsciiSpace (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\n' || c == '\r' || c.toNat == 11 || c.toNat == 12

@[expose] def isAsciiControl (c : Char) : Bool :=
  c.toNat < 32 || c.toNat == 127

@[expose] def isValidSegChar (c : Char) : Bool :=
  c != '/' && c != '\\' && !isAsciiControl c

@[expose] def isValidSeg (seg : List Char) : Bool :=
  !seg.isEmpty && seg != ['.'] && seg != ['.', '.'] && seg.all isValidSegChar

@[expose] def splitSlashChars : List Char → List (List Char)
  | [] => [[]]
  | c :: cs =>
    if c == '/' then
      [] :: splitSlashChars cs
    else
      match splitSlashChars cs with
      | [] => [[c]]
      | seg :: rest => (c :: seg) :: rest

@[expose] def stripLeadingSlash : List Char → List Char
  | '/' :: cs => cs
  | cs => cs

@[expose] def stripTrailingSlash (allowTrailing : Bool) (cs : List Char) : Option (List Char) :=
  match cs.reverse with
  | '/' :: revRest =>
    if allowTrailing then some revRest.reverse else none
  | _ => some cs

@[expose, noinline] def isValidCliPath (allowTrailing : Bool) (s : String) : Bool :=
  let cs := s.toList
  match cs.head?, cs.getLast? with
  | some first, some last =>
    if isAsciiSpace first || isAsciiSpace last then
      false
    else
      let afterLead := stripLeadingSlash cs
      match stripTrailingSlash allowTrailing afterLead with
      | none => false
      | some mid =>
        if mid.isEmpty then
          false
        else
          (splitSlashChars mid).all isValidSeg
  | _, _ => false

end RxDBVerifyCore.CliPath
