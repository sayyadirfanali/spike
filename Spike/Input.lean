import Lean.Data.Json
import Spike.Rules

namespace Spike
open Lean

/-! # Input: JSON request → `BagRequest` -/

inductive Field where
  | cabin
  | weight
  | size
  deriving Repr, DecidableEq

def Field.name : Field → String
  | .cabin  => "cabin"
  | .weight => "weight"
  | .size   => "size"

def Cabin.parse? : String → Option Cabin
  | "main"     => some .main
  | "business" => some .business
  | "first"    => some .first
  | _          => none

def readCabin (v : Json) : Except String Cabin := do
  let s ← v.getStr?
  match Cabin.parse? s with
  | some c => return c
  | none   => throw s!"'{s}' is not one of main, business, first"

/-- A non-negative decimal, exactly: value = mantissa / 10^exponent. -/
def readExact (v : Json) : Except String (Nat × Nat) := do
  let n ← v.getNum?
  if n.mantissa < 0 then throw "the value is negative"
  return (n.mantissa.toNat, n.exponent)

/-- Round `m / 10^e` up to hundredths. This is exact for limits that are
whole hundredths: `x ≤ k` exactly when the rounded-up value is `≤ k`. -/
def ceilHundredths (m e : Nat) : Nat :=
  if e ≤ 2 then
    m * 10 ^ (2 - e)
  else
    let d := 10 ^ (e - 2)
    (m + d - 1) / d

/-- Read a decimal as hundredths, rounded up. -/
def readHundredths (v : Json) : Except String Nat := do
  let (m, e) ← readExact v
  return ceilHundredths m e

/-- The size: a number, or a list with the total `[t]`, or a list with exactly three
dimensions `[l, w, h]`. Three dimensions are added exactly first, and rounded up once
at the end. -/
def readSize (v : Json) : Except String Nat :=
  match v with
  | .arr dims =>
    if dims.size == 1 then
      readHundredths dims[0]!
    else if dims.size != 3 then
      throw "give the size as [total], or as exactly three dimensions [length, width, height]"
    else do
      let parts ← dims.toList.mapM readExact
      let e := parts.foldl (fun acc p => max acc p.2) 0
      let total := parts.foldl (fun acc p => acc + p.1 * 10 ^ (e - p.2)) 0
      return ceilHundredths total e
  | _ => readHundredths v

def isNull : Json → Bool
  | .null => true
  | _     => false

/-- Read an optional field. `null` or an absent field gives `none`. -/
def optField (j : Json) (k : String) (read : Json → Except String α) :
    Except String (Option α) :=
  let v := j.getObjValD k
  if isNull v then pure none
  else ((read v).map some).mapError (fun e => s!"{k}: {e}")

/-- The input for one bag. Each field can be missing. -/
structure BagRequest where
  cabin  : Option Cabin
  weight : Option Nat
  size   : Option Nat

def BagRequest.fromJson? (j : Json) : Except String BagRequest := do
  let c ← optField j "cabin" readCabin
  let w ← optField j "weight" readHundredths
  let s ← optField j "size" readSize
  return ⟨c, w, s⟩

def BagRequest.missing (r : BagRequest) : List Field :=
  (if r.cabin.isNone then [.cabin] else []) ++
  (if r.weight.isNone then [.weight] else []) ++
  (if r.size.isNone then [.size] else [])

/-- A complete request gives a bag. There are no default values. -/
def BagRequest.toBag? (r : BagRequest) : Option BagInput :=
  match r.cabin, r.weight, r.size with
  | some c, some w, some s => some ⟨c, w, s⟩
  | _,      _,      _      => none

end Spike
