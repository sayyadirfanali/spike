import Spike.Output
import Spike.Experimental.Runtime

namespace Spike
open Lean Maize Maize.DMN

/-! # Tests. Each `#eval` prints its result during `lake build`. -/

/-! ## Point queries -/

def PointReply.summary : PointReply → String
  | .answer _ fee _ => s!"answer: ${fee}"
  | .rejected _ _   => "rejected"
  | .clarify m      => s!"clarify: {repr m}"
  | .retry e        => s!"retry: {e}"
  | .refuse r       => s!"refuse: {r}"

def testReply (s : String) : String :=
  match Json.parse s with
  | .ok j    => (handleRequest j).summary
  | .error e => s!"invalid JSON: {e}"

#eval testReply r#"{"cabin": "main", "weight": 60, "size": 50}"#        -- answer: $130
#eval testReply r#"{"cabin": "main", "weight": 40, "size": 63}"#        -- answer: $230
#eval testReply r#"{"cabin": "main", "weight": 75, "size": 64}"#        -- answer: $230
#eval testReply r#"{"cabin": "business", "weight": 60, "size": 50}"#    -- answer: $0
#eval testReply r#"{"cabin": "first", "weight": 101, "size": 50}"#      -- rejected
#eval testReply r#"{"cabin": null, "weight": 40, "size": 50}"#          -- clarify: [Spike.Field.cabin]
#eval testReply r#"{"cabin": "economy", "weight": 40, "size": 50}"#     -- retry: [cabin: …]
#eval testReply r#"{"cabin": "main", "weight": 23.5, "size": 50}"#      -- answer: $30
#eval testReply r#"{"cabin": "main", "weight": 50.5, "size": 40}"#      -- answer: $130
#eval testReply r#"{"cabin": "main", "weight": 50, "size": 40}"#        -- answer: $30
#eval testReply r#"{"cabin": "main", "weight": 50.001, "size": 40}"#    -- answer: $130
#eval testReply r#"{"cabin": "main", "weight": 62.5, "size": 62.01}"#   -- answer: $230
#eval testReply r#"{"cabin": "main", "weight": -5, "size": 40}"#        -- retry: [weight: …]

/-! ## Sizes: a number, [total], or three dimensions added exactly -/

#eval testReply r#"{"cabin": "main", "weight": 40, "size": [62.5]}"#                       -- answer: $230  (total as a list)
#eval testReply r#"{"cabin": "main", "weight": 30, "size": [22, 14, 9]}"#                  -- answer: $30   (45 in)
#eval testReply r#"{"cabin": "main", "weight": 40, "size": [30, 20, 15]}"#                 -- answer: $230  (65 in)
#eval testReply r#"{"cabin": "main", "weight": 40, "size": [20.666, 20.666, 20.666]}"#     -- answer: $30   (61.998 in ≤ 62)
#eval testReply r#"{"cabin": "main", "weight": 40, "size": [20.67, 20.67, 20.67]}"#        -- answer: $230  (62.01 in)
#eval testReply r#"{"cabin": "main", "weight": 40, "size": [30, 20]}"#                     -- retry: [size: …]

/-! ## The decision table -/

#eval (findUniqueConflict feeTable).isNone   -- true: no two rows overlap

/-! ## Runtime proofs (experimental) -/

#eval answerFeeBound 101 116 230   -- YES: no valid bag costs more than $230
#eval answerFeeBound 101 116 229   -- NO: Main cabin, 100 lb, 115 in, fee $230
#eval answerFeeBound 50 62 30      -- YES
#eval answerFeeBound 51 63 30      -- NO: Main cabin, 50.99 lb, 62.99 in, fee $230
#eval answerFeeBound 71 63 130     -- NO: Main cabin, 70.99 lb, 62.99 in, fee $230
#eval answerFeeBound 0 50 0        -- YES: no bag is below 0 lb, so it is true for every bag

/-! ## The gate (experimental) -/

#eval testBadWitness   -- rejected by the kernel: the bag is not a counterexample
#eval testSorry        -- rejected: unsafe axioms [sorryAx]

end Spike
