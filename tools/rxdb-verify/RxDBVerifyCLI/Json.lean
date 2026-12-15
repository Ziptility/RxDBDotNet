module

public section

namespace RxDBVerifyCLI.Json

inductive Value where
  | null
  | bool (b : Bool)
  | int (n : Int)
  | number (raw : String)
  | str (s : String)
  | arr (items : List Value)
  | obj (fields : List (String × Value))

def isWs (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\n' || c == '\r'

def skipWs : List Char → List Char
  | c :: cs => if isWs c then skipWs cs else c :: cs
  | [] => []

def hexVal (c : Char) : Option Nat :=
  let n := c.toNat
  if 48 ≤ n && n ≤ 57 then some (n - 48)
  else if 65 ≤ n && n ≤ 70 then some (n - 55)
  else if 97 ≤ n && n ≤ 102 then some (n - 87)
  else none

def parseHex4 : List Char → Except String (Nat × List Char)
  | c1 :: c2 :: c3 :: c4 :: rest =>
    match hexVal c1, hexVal c2, hexVal c3, hexVal c4 with
    | some d1, some d2, some d3, some d4 =>
      .ok (d1 * 4096 + d2 * 256 + d3 * 16 + d4, rest)
    | _, _, _, _ => .error "invalid \\uXXXX escape in JSON string"
  | _ => .error "truncated \\uXXXX escape in JSON string"

def decodeUnicodeEscape (rest : List Char) : Except String (Char × List Char) := do
  let (code1, rest1) ← parseHex4 rest
  if 0xD800 ≤ code1 && code1 ≤ 0xDBFF then
    match rest1 with
    | '\\' :: 'u' :: rest2 =>
      let (code2, rest3) ← parseHex4 rest2
      if 0xDC00 ≤ code2 && code2 ≤ 0xDFFF then
        let cp := 0x10000 + (code1 - 0xD800) * 0x400 + (code2 - 0xDC00)
        let u := UInt32.ofNat cp
        if h : u.isValidChar then
          .ok (Char.mk u h, rest3)
        else
          .error "invalid Unicode scalar value from surrogate pair"
      else
        .error "expected low surrogate after high surrogate in JSON string"
    | _ => .error "unpaired high surrogate in JSON string"
  else if 0xDC00 ≤ code1 && code1 ≤ 0xDFFF then
    .error "unpaired low surrogate in JSON string"
  else
    let u := UInt32.ofNat code1
    if h : u.isValidChar then
      .ok (Char.mk u h, rest1)
    else
      .error "invalid Unicode code point in JSON string"

def parseStringBody : Nat → List Char → List Char → Except String (String × List Char)
  | 0, _, _ => .error "unterminated JSON string"
  | fuel + 1, acc, cs =>
    match cs with
    | [] => .error "unterminated JSON string"
    | '"' :: rest => .ok (String.ofList acc.reverse, rest)
    | '\\' :: esc :: rest =>
      match esc with
      | '"' => parseStringBody fuel ('"' :: acc) rest
      | '\\' => parseStringBody fuel ('\\' :: acc) rest
      | '/' => parseStringBody fuel ('/' :: acc) rest
      | 'b' => parseStringBody fuel (Char.ofNat 8 :: acc) rest
      | 'f' => parseStringBody fuel (Char.ofNat 12 :: acc) rest
      | 'n' => parseStringBody fuel ('\n' :: acc) rest
      | 'r' => parseStringBody fuel ('\r' :: acc) rest
      | 't' => parseStringBody fuel ('\t' :: acc) rest
      | 'u' =>
        match decodeUnicodeEscape rest with
        | .ok (ch, rest') => parseStringBody fuel (ch :: acc) rest'
        | .error e => .error e
      | _ => .error "invalid escape sequence in JSON string"
    | c :: rest =>
      if c.toNat < 0x20 then
        .error "unescaped control character in JSON string"
      else
        parseStringBody fuel (c :: acc) rest

def isDigit (c : Char) : Bool :=
  let n := c.toNat
  48 ≤ n && n ≤ 57

def takeDigitsRev (acc : List Char) : List Char → List Char × List Char
  | c :: cs => if isDigit c then takeDigitsRev (c :: acc) cs else (acc, c :: cs)
  | [] => (acc, [])

def digitsToNat (acc : Nat) : List Char → Nat
  | [] => acc
  | c :: cs => digitsToNat (acc * 10 + (c.toNat - 48)) cs

def parseNumber (cs : List Char) : Except String (Value × List Char) :=
  let (neg, afterSign) :=
    match cs with
    | '-' :: rest => (true, rest)
    | _ => (false, cs)
  let intPart : Except String (List Char × List Char) :=
    match afterSign with
    | '0' :: c :: _ =>
      if isDigit c then .error "leading zero in JSON number"
      else .ok (['0'], afterSign.drop 1)
    | '0' :: [] => .ok (['0'], [])
    | c :: rest =>
      if isDigit c then
        let (revDigits, rem) := takeDigitsRev [c] rest
        .ok (revDigits.reverse, rem)
      else
        .error "invalid JSON number"
    | [] => .error "invalid JSON number"
  match intPart with
  | .error e => .error e
  | .ok (intDigits, rem1) =>
    let fracPart : Except String (Bool × List Char × List Char) :=
      match rem1 with
      | '.' :: rest =>
        let (revFrac, rem2) := takeDigitsRev [] rest
        if revFrac.isEmpty then .error "missing fraction digits in JSON number"
        else .ok (true, '.' :: revFrac.reverse, rem2)
      | _ => .ok (false, [], rem1)
    match fracPart with
    | .error e => .error e
    | .ok (hasFrac, fracChars, rem2) =>
      let expPart : Except String (Bool × List Char × List Char) :=
        match rem2 with
        | eCh :: rest =>
          if eCh == 'e' || eCh == 'E' then
            let (signChars, afterExpSign) :=
              match rest with
              | '+' :: r => (['+'], r)
              | '-' :: r => (['-'], r)
              | r => ([], r)
            let (revExp, rem3) := takeDigitsRev [] afterExpSign
            if revExp.isEmpty then .error "missing exponent digits in JSON number"
            else .ok (true, eCh :: (signChars ++ revExp.reverse), rem3)
          else
            .ok (false, [], rem2)
        | [] => .ok (false, [], [])
      match expPart with
      | .error e => .error e
      | .ok (hasExp, expChars, rem3) =>
        if !hasFrac && !hasExp then
          let mag := digitsToNat 0 intDigits
          let signed : Int := if neg then -Int.ofNat mag else Int.ofNat mag
          .ok (.int signed, rem3)
        else
          let prefixChars := if neg then ['-'] else []
          .ok (.number (String.ofList (prefixChars ++ intDigits ++ fracChars ++ expChars)), rem3)

def hasKey (k : String) : List (String × Value) → Bool
  | [] => false
  | (k', _) :: rest => k == k' || hasKey k rest

mutual

def parseValue (fuel depth : Nat) (cs : List Char) : Except String (Value × List Char) :=
  match fuel, depth with
  | 0, _ => .error "JSON parser fuel exhausted"
  | _, 0 => .error "JSON nesting depth exceeded"
  | fuel' + 1, depth' + 1 =>
    match skipWs cs with
    | [] => .error "unexpected end of JSON input"
    | 'n' :: 'u' :: 'l' :: 'l' :: rest => .ok (.null, rest)
    | 't' :: 'r' :: 'u' :: 'e' :: rest => .ok (.bool true, rest)
    | 'f' :: 'a' :: 'l' :: 's' :: 'e' :: rest => .ok (.bool false, rest)
    | '"' :: rest =>
      match parseStringBody (rest.length + 1) [] rest with
      | .ok (s, rem) => .ok (.str s, rem)
      | .error e => .error e
    | '[' :: rest =>
      match skipWs rest with
      | ']' :: rem => .ok (.arr [], rem)
      | nonEmpty => parseArrayTail fuel' depth' [] nonEmpty
    | '{' :: rest =>
      match skipWs rest with
      | '}' :: rem => .ok (.obj [], rem)
      | nonEmpty => parseObjectTail fuel' depth' [] nonEmpty
    | c :: rest =>
      if c == '-' || isDigit c then
        parseNumber (c :: rest)
      else
        .error s!"unexpected character '{c}' in JSON"

def parseArrayTail (fuel depth : Nat) (acc : List Value) (cs : List Char) :
    Except String (Value × List Char) :=
  match fuel with
  | 0 => .error "JSON array parser fuel exhausted"
  | fuel' + 1 =>
    match parseValue fuel' depth cs with
    | .error e => .error e
    | .ok (v, rem) =>
      let acc' := v :: acc
      match skipWs rem with
      | ',' :: rest => parseArrayTail fuel' depth acc' rest
      | ']' :: rest => .ok (.arr acc'.reverse, rest)
      | _ => .error "expected ',' or ']' in JSON array"

def parseObjectTail (fuel depth : Nat) (acc : List (String × Value)) (cs : List Char) :
    Except String (Value × List Char) :=
  match fuel with
  | 0 => .error "JSON object parser fuel exhausted"
  | fuel' + 1 =>
    match skipWs cs with
    | '"' :: rest =>
      match parseStringBody (rest.length + 1) [] rest with
      | .error e => .error e
      | .ok (key, rem1) =>
        if hasKey key acc then
          .error s!"duplicate JSON object key '{key}'"
        else
          match skipWs rem1 with
          | ':' :: rem2 =>
            match parseValue fuel' depth rem2 with
            | .error e => .error e
            | .ok (v, rem3) =>
              let acc' := (key, v) :: acc
              match skipWs rem3 with
              | ',' :: rest2 => parseObjectTail fuel' depth acc' rest2
              | '}' :: rest2 => .ok (.obj acc'.reverse, rest2)
              | _ => .error "expected ',' or '}' in JSON object"
          | _ => .error "expected ':' after JSON object key"
    | _ => .error "expected string key in JSON object"

end

def parse (input : String) : Except String Value :=
  let cs := input.toList
  match parseValue (cs.length * 2 + 4) 128 cs with
  | .error e => .error e
  | .ok (v, rem) =>
    if (skipWs rem).isEmpty then
      .ok v
    else
      .error "trailing characters after JSON value"

def lookupField (fields : List (String × Value)) (key : String) : Option Value :=
  match fields with
  | [] => none
  | (k, v) :: rest => if k == key then some v else lookupField rest key

end RxDBVerifyCLI.Json
