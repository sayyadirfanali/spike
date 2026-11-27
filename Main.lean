import Spike.Output
import Spike.Experimental.Runtime

/-- `spike prove W X Y` runs the runtime prover. Anything else is a point query. -/
unsafe def main (args : List String) : IO Unit := do
  match args with
  | ["prove", w, x, y] =>
    match w.toNat?, x.toNat?, y.toNat? with
    | some w, some x, some y =>
      let r ← Spike.proveIO w x y
      IO.println r
    | _, _, _ => IO.println "usage: spike prove W X Y  (whole numbers)"
  | _ => Spike.run args
