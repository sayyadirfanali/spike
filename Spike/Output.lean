import Spike.Reply
import Spike.Show

namespace Spike
open Lean

/-! # Output: `PointReply` → JSON, and the point-query binary -/

def PointReply.render : PointReply → Json
  | .answer b fee _ =>
    let w := showHundredths b.weight
    let s := showHundredths b.size
    Json.mkObj
      [("kind", toJson "answer"), ("verified", toJson true), ("fee", toJson fee),
       ("statement", toJson s!"The fee for a {b.cabin.label} bag of {w} lb and {s} in is ${fee}.")]
  | .rejected b _ =>
    let w := showHundredths b.weight
    let s := showHundredths b.size
    Json.mkObj
      [("kind", toJson "rejected"), ("verified", toJson true),
       ("statement", toJson s!"The airline does not accept a bag of {w} lb and {s} in. The limits are 100 lb and 115 in.")]
  | .clarify missing =>
    let names := ", ".intercalate (missing.map Field.name)
    Json.mkObj
      [("kind", toJson "clarify"), ("missing", toJson (missing.map Field.name)),
       ("statement", toJson s!"I need more information: {names}.")]
  | .retry errors =>
    Json.mkObj [("kind", toJson "retry"), ("errors", toJson errors)]
  | .refuse reason =>
    Json.mkObj [("kind", toJson "refuse"), ("reason", toJson reason)]

def handleString (s : String) : String :=
  match Json.parse s with
  | .ok j    => (handleRequest j).render.pretty
  | .error e => (PointReply.retry [s!"invalid JSON: {e}"]).render.pretty

partial def readAll (s : IO.FS.Stream) (acc : String := "") : IO String := do
  let line ← s.getLine
  if line.isEmpty then return acc else readAll s (acc ++ line)

/-- `spike request.json`, or the request on stdin. -/
def run (args : List String) : IO Unit := do
  match args with
  | [path] =>
    let input ← IO.FS.readFile path
    IO.println (handleString input)
  | _ =>
    let stdin ← IO.getStdin
    let input ← readAll stdin
    IO.println (handleString input)

end Spike
