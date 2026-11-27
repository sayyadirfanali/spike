import Spike.Rules

namespace Spike

/-! # Display helpers

These are in their own file, so that `Spike.Runtime` can use them without
importing Maize and Mathlib. -/

/-- 5050 → "50.5", 6000 → "60", 5001 → "50.01". -/
def showHundredths (n : Nat) : String :=
  let i := n / 100
  let f := n % 100
  if f == 0 then s!"{i}"
  else if f % 10 == 0 then s!"{i}.{f / 10}"
  else if f < 10 then s!"{i}.0{f}"
  else s!"{i}.{f}"

def Cabin.label : Cabin → String
  | .main     => "Main cabin"
  | .business => "Business"
  | .first    => "First"

end Spike
