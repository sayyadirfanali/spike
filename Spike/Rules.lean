namespace Spike

/-! # Rulebook

Weights are in hundredths of a pound. Sizes are in hundredths of an inch (L + W + H).
Fees are in whole US dollars. This file has no imports: it is the part that the
proofs are about. -/

/-- `n` pounds, in hundredths of a pound. -/
@[simp] def lb (n : Nat) : Nat := n * 100

/-- `n` inches, in hundredths of an inch. -/
@[simp] def inch (n : Nat) : Nat := n * 100

inductive Cabin where
  | main
  | business
  | first
  deriving Repr, DecidableEq

structure BagInput where
  cabin  : Cabin
  weight : Nat -- hundredths of a lb
  size   : Nat -- hundredths of an in
  deriving Repr, DecidableEq

def BagInput.isValid (b : BagInput) : Prop :=
  b.weight ≤ lb 100 ∧ b.size ≤ inch 115

/-- Validity is decidable, so `decide` and the kernel can evaluate it. -/
instance (b : BagInput) : Decidable b.isValid :=
  inferInstanceAs (Decidable (b.weight ≤ lb 100 ∧ b.size ≤ inch 115))

@[simp]
def baseFee : Cabin → Nat
  | .main     => 30
  | .business => 0
  | .first    => 0

@[simp]
def overweightFee (c : Cabin) (w : Nat) : Nat :=
  match c with
  | .main =>
    if w ≤ lb 50 then 0
    else if w ≤ lb 70 then 100
    else 200
  | .business | .first =>
    if w ≤ lb 70 then 0
    else 200

@[simp]
def oversizeFee (s : Nat) : Nat :=
  if s ≤ inch 62 then 0 else 200

@[simp]
def bagFee (b : BagInput) : Option Nat :=
  if b.weight ≤ lb 100 ∧ b.size ≤ inch 115 then
    some (baseFee b.cabin + max (overweightFee b.cabin b.weight) (oversizeFee b.size))
  else
    none

/-- The fee of a valid bag, without the `Option`. -/
def feeCore (b : BagInput) : Nat :=
  baseFee b.cabin + max (overweightFee b.cabin b.weight) (oversizeFee b.size)

/-- For a valid bag, `feeCore` is the fee that `bagFee` computes. -/
theorem bagFee_of_valid {b : BagInput} (h : b.isValid) : bagFee b = some (feeCore b) := by
  unfold BagInput.isValid at h
  unfold bagFee feeCore
  rw [ite_eq_left h]

/-- Adding weight to a valid bag never makes the fee cheaper. -/
theorem weight_monotone (c : Cabin) (w1 w2 s : Nat)
    (h1 : w1 ≤ lb 100) (h2 : w2 ≤ lb 100) (hs : s ≤ inch 115) (hw : w1 ≤ w2) :
    ∃ f1 f2,
      bagFee ⟨c, w1, s⟩ = some f1 ∧
      bagFee ⟨c, w2, s⟩ = some f2 ∧
      f1 ≤ f2 := by
  simp only [lb, inch] at h1 h2 hs
  simp [*]
  cases c <;> grind [baseFee, oversizeFee, overweightFee]

end Spike
