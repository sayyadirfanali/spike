import Maize.DMN
import Spike.Rules

namespace Spike
open Maize Maize.DMN

/-! # The fee rules as a DMN decision table

This table is the specification of the point answers. It is read directly from the
rulebook. Weights and sizes are in hundredths of a pound and of an inch, so the
ranges are closed and leave no gaps. A bag over 100 lb or over 115 in matches no row:
`noMatch` means "rejected". -/

inductive FeeCond where
  | cabin
  | weight
  | size
  deriving DecidableEq

instance : Fintype FeeCond where
  elems := {FeeCond.cabin, FeeCond.weight, FeeCond.size}
  complete := by
    intro c
    cases c <;> simp

inductive FeeAsrt where
  | fee
  deriving DecidableEq

instance : Fintype FeeAsrt where
  elems := {FeeAsrt.fee}
  complete := by
    intro a
    cases a
    simp

/-- A row: a test for the cabin, the weight and the size, and the fee. -/
def feeRow (cabinTest weightTest sizeTest : Test) (fee : Int) : Clause dmn FeeCond FeeAsrt where
  expects
    | .cabin  => cabinTest
    | .weight => weightTest
    | .size   => sizeTest
  asserts
    | .fee => some (.int fee)

def mainCabin : Test := .eq (.str "main")
def otherCabin : Test := .oneOf [.str "business", .str "first"]

/-- `[lo..hi]`, both ends included. -/
def closed (lo hi : Int) : Test := .range lo hi true true

def feeTable : Table dmn FeeCond FeeAsrt :=
  ⟨[feeRow mainCabin  (closed 0 5000)     (closed 0 6200)     30,
    feeRow mainCabin  (closed 0 5000)     (closed 6201 11500) 230,
    feeRow mainCabin  (closed 5001 7000)  (closed 0 6200)     130,
    feeRow mainCabin  (closed 5001 7000)  (closed 6201 11500) 230,
    feeRow mainCabin  (closed 7001 10000) (closed 0 11500)    230,
    feeRow otherCabin (closed 0 7000)     (closed 0 6200)     0,
    feeRow otherCabin (closed 0 7000)     (closed 6201 11500) 200,
    feeRow otherCabin (closed 7001 10000) (closed 0 11500)    200]⟩

/-- At most one row may match a bag. -/
def feeDecision : Decision FeeCond FeeAsrt := ⟨feeTable, .unique⟩

def Cabin.value : Cabin → Value
  | .main     => .str "main"
  | .business => .str "business"
  | .first    => .str "first"

/-- The facts for one bag. -/
def toIs (b : BagInput) : Is dmn FeeCond
  | .cabin  => b.cabin.value
  | .weight => .int b.weight
  | .size   => .int b.size

/-- No two rows overlap. Maize's conflict search finds nothing, checked by the kernel. -/
theorem feeTable_unique : (findUniqueConflict feeTable).isNone := by
  decide

/-- So the table never reports a violation, for any facts. -/
theorem feeDecision_never_violates (i : Is dmn FeeCond) :
    feeDecision.eval i .fee ≠ .violation :=
  findUniqueConflict_none_never_violates (Option.isNone_iff_eq_none.mp feeTable_unique) i .fee

end Spike
