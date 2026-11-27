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

/-- Read a decimal as hundredths. Round up past 2 decimal places;
this is exact for limits that are whole hundredths. -/
def readHundredths (v : Json) : Except String Nat := do
  let n ← v.getNum?
  if n.mantissa < 0 then throw "the value is negative"
  let m := n.mantissa.toNat
  if n.exponent ≤ 2 then
    return m * 10 ^ (2 - n.exponent)
  else
    let d := 10 ^ (n.exponent - 2)
    return (m + d - 1) / d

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
  let s ← optField j "size" readHundredths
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
