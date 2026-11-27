import Lean
import Spike.Experimental.Bounds
import Spike.Show

namespace Spike
open Lean

/-! # Runtime: an experimental runtime prover for `feeBound`

This file does not import Maize or Mathlib, so the binary can load a small environment.
Nothing in this file is trusted, except `kernelCheck`. The search and the tactic
only propose terms; the kernel accepts or rejects them, and the axiom check
rejects proofs that cheat. -/

def showBag (b : BagInput) : String :=
  s!"{b.cabin.label}, {showHundredths b.weight} lb, {showHundredths b.size} in, fee ${feeCore b}"

/-! ## Building expressions -/

def Cabin.expr : Cabin → Expr
  | .main     => mkConst ``Cabin.main
  | .business => mkConst ``Cabin.business
  | .first    => mkConst ``Cabin.first

def BagInput.expr (b : BagInput) : Expr :=
  mkApp3 (mkConst ``BagInput.mk) b.cabin.expr (mkNatLit b.weight) (mkNatLit b.size)

/-! ## The prover -/

open Meta Elab Term in
/-- Run the fixed tactic on `goal`. Returns a complete proof term, or an error.
The tactic steps are the same as in `Spike.feeBound_max`. -/
def runFeeAuto (goal : Expr) : TermElabM (Except String Expr) := do
  let mvar ← mkFreshExprMVar goal MetavarKind.syntheticOpaque
  let tac ← `(tactic| (unfold feeBound
                       intro ⟨c, w, s⟩ hv hw hs
                       simp only [BagInput.isValid, feeCore, lb, inch] at *
                       cases c <;> simp only [baseFee, overweightFee, oversizeFee, lb, inch] <;> grind))
  try
    let remaining ← withoutErrToSorry (Tactic.run mvar.mvarId! (Tactic.evalTactic tac))
    unless remaining.isEmpty do
      return .error "goals remain"
  catch e =>
    let msg ← e.toMessageData.toString
    return .error msg
  let proof ← instantiateMVars mvar
  if proof.hasMVar then
    return .error "the proof has holes"
  return .ok proof

open Meta Elab Term in
/-- The gate. Add `proof : type` as a theorem (the kernel check), then check its axioms.
The theorem is not kept. Returns the axioms, or an error. -/
def kernelCheck (type proof : Expr) : TermElabM (Except String (List Name)) :=
  withoutModifyingEnv do
    let name ← mkFreshUserName `spike_runtime
    let decl := Declaration.thmDecl { name, levelParams := [], type, value := proof }
    try
      withTheReader Core.Context
          (fun ctx => { ctx with options := ctx.options.setBool `Elab.async false }) do
        addDecl decl
    catch e =>
      let msg ← e.toMessageData.toString
      return .error s!"rejected by the kernel: {msg}"
    let axioms ← collectAxioms name
    let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
    let bad := axioms.filter (fun a => !allowed.contains a)
    if bad.isEmpty then
      return .ok axioms.toList
    else
      return .error s!"unsafe axioms: {bad.toList}"

open Meta Elab Term in
/-- Answer "is feeBound W X Y true?" with a kernel-checked counterexample
or a kernel-checked proof. Otherwise refuse. -/
def answerFeeBound (W X Y : Nat) : TermElabM String := do
  let goal := mkApp3 (mkConst ``feeBound) (mkNatLit W) (mkNatLit X) (mkNatLit Y)
  match findCounterexample W X Y with
  | some b =>
    -- A counterexample: the proof is the lemma applied to the bag and `rfl`.
    let refl ← mkEqRefl (mkConst ``Bool.true)
    let proof := mkApp5 (mkConst ``not_feeBound_of_check)
      (mkNatLit W) (mkNatLit X) (mkNatLit Y) b.expr refl
    let r ← kernelCheck (mkNot goal) proof
    match r with
    | .ok axioms => return s!"NO. Counterexample, kernel-checked (axioms {axioms}): {showBag b}"
    | .error e   => return s!"refuse: the counterexample was not accepted: {e}"
  | none =>
    -- No counterexample: try to prove the statement.
    let r ← runFeeAuto goal
    match r with
    | .error e => return s!"refuse: no counterexample and no proof ({e})"
    | .ok proof =>
      let k ← kernelCheck goal proof
      match k with
      | .ok axioms => return s!"YES, for every valid bag. Proof kernel-checked (axioms {axioms})"
      | .error e   => return s!"refuse: {e}"

/-! ## Gate tests: the untrusted parts cannot cheat -/

open Meta Elab Term in
/-- A lying search: it claims that Main, 0 lb, 0 in ($30) breaks "fee ≤ $230". -/
def testBadWitness : TermElabM String := do
  let goal := mkApp3 (mkConst ``feeBound) (mkNatLit 101) (mkNatLit 116) (mkNatLit 230)
  let b : BagInput := ⟨.main, 0, 0⟩
  let refl ← mkEqRefl (mkConst ``Bool.true)
  let proof := mkApp5 (mkConst ``not_feeBound_of_check)
    (mkNatLit 101) (mkNatLit 116) (mkNatLit 230) b.expr refl
  let r ← kernelCheck (mkNot goal) proof
  match r with
  | .ok _    => return "ACCEPTED: this would be a bug"
  | .error e => return s!"rejected, as expected: {e}"

open Meta Elab Term in
/-- A fake proof: `sorry` for a false statement. -/
def testSorry : TermElabM String := do
  let goal := mkApp3 (mkConst ``feeBound) (mkNatLit 101) (mkNatLit 116) (mkNatLit 229)
  let proof ← mkSorry goal false
  let r ← kernelCheck goal proof
  match r with
  | .ok _    => return "ACCEPTED: this would be a bug"
  | .error e => return s!"rejected, as expected: {e}"

/-! ## Running the prover from a binary -/

/-- Load an environment with the rules and `feeBound`, then run `answerFeeBound`.
`unsafe`, because `enableInitializersExecution` runs the setup code of loaded modules.
The environment only needs `Spike.Experimental.Bounds`: the prover's terms refer to nothing else. -/
unsafe def proveIO (W X Y : Nat) : IO String := do
  enableInitializersExecution
  let sysroot ← findSysroot
  initSearchPath sysroot
  let env ← importModules #[{ module := `Spike.Experimental.Bounds }] {} (trustLevel := 1024) (loadExts := true)
  let ctx : Core.Context :=
    { fileName := "<spike>", fileMap := default, maxHeartbeats := 200000 * 1000 }
  let st : Core.State := { env }
  let metaAction := Lean.Elab.Term.TermElabM.run' (answerFeeBound W X Y)
  let coreAction := Lean.Meta.MetaM.run' metaAction
  let (result, _) ← coreAction.toIO ctx st
  return result

end Spike
