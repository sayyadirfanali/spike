import Spike.Input
import Spike.Verified
import Spike.Table

namespace Spike
open Lean Maize Maize.DMN

/-! # Reply: `BagRequest` → `PointReply`

The fee comes from the decision table. `answer` and `rejected` need a `Verified`
value for the table's result. -/

inductive PointReply where
  | answer   (b : BagInput) (fee : Int)
             (v : Verified (feeDecision.eval (toIs b) .fee = .one (some (.int fee))))
  | rejected (b : BagInput) (v : Verified (feeDecision.eval (toIs b) .fee = .noMatch))
  | clarify  (missing : List Field)
  | retry    (errors : List String)
  | refuse   (reason : String)

def decideBag (b : BagInput) : PointReply :=
  match feeDecision.eval (toIs b) .fee with
  | .one (some (.int f)) =>
    match Verified.ofDecide (feeDecision.eval (toIs b) .fee = .one (some (.int f))) with
    | some v => .answer b f v
    | none   => .refuse "internal error: the table check failed"
  | .noMatch =>
    match Verified.ofDecide (feeDecision.eval (toIs b) .fee = .noMatch) with
    | some v => .rejected b v
    | none   => .refuse "internal error: the table check failed"
  | _ => .refuse "internal error: the table gave no single fee"

def handleRequest (j : Json) : PointReply :=
  match BagRequest.fromJson? j with
  | .error e => .retry [e]
  | .ok r =>
    match r.toBag? with
    | some b => decideBag b
    | none   => .clarify r.missing

end Spike
