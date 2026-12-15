module

public section

namespace RxDBVerifyCLI.Sha256

def hasDivisorFrom (n d : Nat) : Nat → Bool
  | 0 => false
  | fuel + 1 =>
    if d * d > n then false
    else if n % d == 0 then true
    else hasDivisorFrom n (d + 1) fuel

def isPrime (n : Nat) : Bool :=
  n ≥ 2 && !hasDivisorFrom n 2 n

def firstPrimesGo (need candidate : Nat) : Nat → List Nat
  | 0 => []
  | fuel + 1 =>
    if need == 0 then []
    else if isPrime candidate then
      candidate :: firstPrimesGo (need - 1) (candidate + 1) fuel
    else
      firstPrimesGo need (candidate + 1) fuel

def firstPrimes (count : Nat) : List Nat :=
  firstPrimesGo count 2 (count * 10 + 16)

def bsearchRoot (target pow : Nat) (lo hi : Nat) : Nat → Nat
  | 0 => lo
  | fuel + 1 =>
    if lo + 1 ≥ hi then lo
    else
      let mid := (lo + hi) / 2
      if mid ^ pow ≤ target then
        bsearchRoot target pow mid hi fuel
      else
        bsearchRoot target pow lo mid fuel

def fracRootWord (pow prime : Nat) : UInt32 :=
  let scaled := prime * (1 <<< (32 * pow))
  let root := bsearchRoot scaled pow 0 (1 <<< 36) 40
  UInt32.ofNat (root % (1 <<< 32))

def initDigest : Array UInt32 :=
  ((firstPrimes 8).map (fracRootWord 2)).toArray

def roundKeys : Array UInt32 :=
  ((firstPrimes 64).map (fracRootWord 3)).toArray

def rotRight (x shift : UInt32) : UInt32 :=
  (x >>> shift) ||| (x <<< (32 - shift))

def wordAt (a : Array UInt32) (i : Nat) : UInt32 :=
  if h : i < a.size then a[i] else 0

def byteAt (bs : ByteArray) (i : Nat) : UInt8 :=
  if h : i < bs.size then bs[i] else 0

def readBeWord (bs : ByteArray) (offset : Nat) : UInt32 :=
  ((byteAt bs offset).toUInt32 <<< 24) |||
  ((byteAt bs (offset + 1)).toUInt32 <<< 16) |||
  ((byteAt bs (offset + 2)).toUInt32 <<< 8) |||
  (byteAt bs (offset + 3)).toUInt32

def loadInitialWords (bs : ByteArray) (blockOffset idx : Nat) (acc : Array UInt32) :
    Nat → Array UInt32
  | 0 => acc
  | fuel + 1 =>
    loadInitialWords bs blockOffset (idx + 1) (acc.push (readBeWord bs (blockOffset + idx * 4))) fuel

def expandSchedule (idx : Nat) (w : Array UInt32) : Nat → Array UInt32
  | 0 => w
  | fuel + 1 =>
    let w15 := wordAt w (idx - 15)
    let w2 := wordAt w (idx - 2)
    let s0 := (rotRight w15 7) ^^^ (rotRight w15 18) ^^^ (w15 >>> 3)
    let s1 := (rotRight w2 17) ^^^ (rotRight w2 19) ^^^ (w2 >>> 10)
    let nextW := wordAt w (idx - 16) + s0 + wordAt w (idx - 7) + s1
    expandSchedule (idx + 1) (w.push nextW) fuel

def buildSchedule (bs : ByteArray) (blockOffset : Nat) : Array UInt32 :=
  let base := loadInitialWords bs blockOffset 0 (Array.mkEmpty 64) 16
  expandSchedule 16 base 48

structure State where
  v0 : UInt32
  v1 : UInt32
  v2 : UInt32
  v3 : UInt32
  v4 : UInt32
  v5 : UInt32
  v6 : UInt32
  v7 : UInt32

def runRounds (keys sched : Array UInt32) (idx : Nat) (st : State) : Nat → State
  | 0 => st
  | fuel + 1 =>
    let big1 := (rotRight st.v4 6) ^^^ (rotRight st.v4 11) ^^^ (rotRight st.v4 25)
    let choose := (st.v4 &&& st.v5) ^^^ ((st.v4 ^^^ 0xffffffff) &&& st.v6)
    let tmp1 := st.v7 + big1 + choose + wordAt keys idx + wordAt sched idx
    let big0 := (rotRight st.v0 2) ^^^ (rotRight st.v0 13) ^^^ (rotRight st.v0 22)
    let majority := (st.v0 &&& st.v1) ^^^ (st.v0 &&& st.v2) ^^^ (st.v1 &&& st.v2)
    let tmp2 := big0 + majority
    let next : State :=
      { v0 := tmp1 + tmp2
        v1 := st.v0
        v2 := st.v1
        v3 := st.v2
        v4 := st.v3 + tmp1
        v5 := st.v4
        v6 := st.v5
        v7 := st.v6 }
    runRounds keys sched (idx + 1) next fuel

def compressBlock (keys : Array UInt32) (bs : ByteArray) (blockOffset : Nat) (st : State) : State :=
  let sched := buildSchedule bs blockOffset
  let fin := runRounds keys sched 0 st 64
  { v0 := st.v0 + fin.v0
    v1 := st.v1 + fin.v1
    v2 := st.v2 + fin.v2
    v3 := st.v3 + fin.v3
    v4 := st.v4 + fin.v4
    v5 := st.v5 + fin.v5
    v6 := st.v6 + fin.v6
    v7 := st.v7 + fin.v7 }

def appendZeros (bs : ByteArray) : Nat → ByteArray
  | 0 => bs
  | n + 1 => appendZeros (bs.push 0) n

def appendBe64 (bs : ByteArray) (bitLen : UInt64) : ByteArray :=
  let bs := bs.push (UInt8.ofNat ((bitLen >>> 56) &&& 0xff).toNat)
  let bs := bs.push (UInt8.ofNat ((bitLen >>> 48) &&& 0xff).toNat)
  let bs := bs.push (UInt8.ofNat ((bitLen >>> 40) &&& 0xff).toNat)
  let bs := bs.push (UInt8.ofNat ((bitLen >>> 32) &&& 0xff).toNat)
  let bs := bs.push (UInt8.ofNat ((bitLen >>> 24) &&& 0xff).toNat)
  let bs := bs.push (UInt8.ofNat ((bitLen >>> 16) &&& 0xff).toNat)
  let bs := bs.push (UInt8.ofNat ((bitLen >>> 8) &&& 0xff).toNat)
  bs.push (UInt8.ofNat (bitLen &&& 0xff).toNat)

def padMessage (bs : ByteArray) : ByteArray :=
  let bitLen : UInt64 := UInt64.ofNat bs.size * 8
  let withOne := bs.push 0x80
  let rem := withOne.size % 64
  let padZeros := if rem ≤ 56 then 56 - rem else 120 - rem
  appendBe64 (appendZeros withOne padZeros) bitLen

def processBlocks (keys : Array UInt32) (padded : ByteArray) (offset : Nat) (st : State) :
    Nat → State
  | 0 => st
  | fuel + 1 =>
    let st' := compressBlock keys padded offset st
    processBlocks keys padded (offset + 64) st' fuel

def nibbleHex (n : Nat) : Char :=
  if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)

def wordHex (w : UInt32) : String :=
  let d0 := nibbleHex ((w >>> 28) &&& 0xf).toNat
  let d1 := nibbleHex ((w >>> 24) &&& 0xf).toNat
  let d2 := nibbleHex ((w >>> 20) &&& 0xf).toNat
  let d3 := nibbleHex ((w >>> 16) &&& 0xf).toNat
  let d4 := nibbleHex ((w >>> 12) &&& 0xf).toNat
  let d5 := nibbleHex ((w >>> 8) &&& 0xf).toNat
  let d6 := nibbleHex ((w >>> 4) &&& 0xf).toNat
  let d7 := nibbleHex (w &&& 0xf).toNat
  String.ofList [d0, d1, d2, d3, d4, d5, d6, d7]

def sha256Hex (bs : ByteArray) : String :=
  let h := initDigest
  let keys := roundKeys
  let st0 : State :=
    { v0 := wordAt h 0
      v1 := wordAt h 1
      v2 := wordAt h 2
      v3 := wordAt h 3
      v4 := wordAt h 4
      v5 := wordAt h 5
      v6 := wordAt h 6
      v7 := wordAt h 7 }
  let padded := padMessage bs
  let numBlocks := padded.size / 64
  let fin := processBlocks keys padded 0 st0 numBlocks
  wordHex fin.v0 ++ wordHex fin.v1 ++ wordHex fin.v2 ++ wordHex fin.v3 ++
    wordHex fin.v4 ++ wordHex fin.v5 ++ wordHex fin.v6 ++ wordHex fin.v7

end RxDBVerifyCLI.Sha256
