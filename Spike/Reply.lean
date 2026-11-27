import Spike.Input
import Spike.Verified

namespace Spike
open Lean

/-! # Reply: `BagRequest` → `PointReply` -/

/-- `answer` and `rejected` need a `Verified` value. -/
inductive PointReply where
  | answer   (b : BagInput) (fee : Nat) (v : Verified (bagFee b = some fee))
  | rejected (b : BagInput) (v : Verified (bagFee b = none))
  | clarify  (missing : List Field)
  | retry    (errors : List String)
  | refuse   (reason : String)

def decideBag (b : BagInput) : PointReply :=
  match bagFee b with
  | some f =>
    match Verified.ofDecide (bagFee b = some f) with
    | some v => .answer b f v
    | none   => .refuse "internal error: the fee check failed"
  | none =>
    match Verified.ofDecide (bagFee b = none) with
    | some v => .rejected b v
    | none   => .refuse "internal error: the rejection check failed"

def handleRequest (j : Json) : PointReply :=
  match BagRequest.fromJson? j with
  | .error e => .retry [e]
  | .ok r =>
    match r.toBag? with
    | some b => decideBag b
    | none   => .clarify r.missing

end Spike
