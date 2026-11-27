namespace Spike

/-! # Verified

A `Verified P` holds a proof of `P`. The constructor is private to this file,
so `Verified.ofDecide` is the only way to make one. -/

structure Verified (P : Prop) : Type where
  private mk ::
  proof : P

/-- The only way to make a `Verified` value: it exists only if `P` is true. -/
def Verified.ofDecide (P : Prop) [Decidable P] : Option (Verified P) :=
  if h : P then some ⟨h⟩ else none

end Spike
