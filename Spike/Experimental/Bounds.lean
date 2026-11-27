import Spike.Rules

namespace Spike

/-! # Bounds: the property `feeBound`, and how to refute it

Everything here is pure Lean. The runtime prover (`Spike.Runtime`) builds terms
that refer to these definitions, and the kernel checks them against this file. -/

/-- "Every valid bag below W lb and below X in has a fee of at most $Y." -/
def feeBound (W X Y : Nat) : Prop :=
  ∀ b : BagInput, b.isValid → b.weight < lb W → b.size < inch X → feeCore b ≤ Y

/-! The same tactic steps as in `Spike.runFeeAuto`. Keep both copies identical:
these theorems check, at compile time, that the steps prove true goals. -/

theorem feeBound_max : feeBound 101 116 230 := by
  unfold feeBound
  intro ⟨c, w, s⟩ hv hw hs
  simp only [BagInput.isValid, feeCore, lb, inch] at *
  cases c <;> simp only [baseFee, overweightFee, oversizeFee, lb, inch] <;> grind

theorem feeBound_low : feeBound 50 62 30 := by
  unfold feeBound
  intro ⟨c, w, s⟩ hv hw hs
  simp only [BagInput.isValid, feeCore, lb, inch] at *
  cases c <;> simp only [baseFee, overweightFee, oversizeFee, lb, inch] <;> grind

/-- True if `b` is a valid bag in the region that breaks the bound. -/
def isCounterexample (W X Y : Nat) (b : BagInput) : Bool :=
  decide (b.isValid ∧ b.weight < lb W ∧ b.size < inch X ∧ Y < feeCore b)

/-- One checked counterexample refutes the bound. Proved once, at compile time. -/
theorem not_feeBound_of_check (W X Y : Nat) (b : BagInput)
    (h : isCounterexample W X Y b = true) : ¬ feeBound W X Y := by
  unfold isCounterexample at h
  obtain ⟨hv, hw, hs, hf⟩ := of_decide_eq_true h
  intro hall
  have := hall b hv hw hs
  omega

/-- Candidate bags: one per cabin, at the heaviest and largest corner of the region.
The fee never decreases with weight or size, so if any bag in the region breaks the
bound, this corner does. The search is not trusted: the kernel checks its result. -/
def candidates (W X : Nat) : List BagInput :=
  if W = 0 ∨ X = 0 then []
  else
    let w := min (lb W - 1) (lb 100)
    let s := min (inch X - 1) (inch 115)
    [⟨.main, w, s⟩, ⟨.business, w, s⟩, ⟨.first, w, s⟩]

def findCounterexample (W X Y : Nat) : Option BagInput :=
  (candidates W X).find? (isCounterexample W X Y)

end Spike
