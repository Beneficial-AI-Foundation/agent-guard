import Lean

/-!
# check-axioms

Two mechanical checks on a built `Guard` library.

1. **Axioms.** Every declaration in a `Guard.*` module must depend only on Lean's
   standard three (`propext`, `Classical.choice`, `Quot.sound`). That catches
   `sorry` (`sorryAx`), `native_decide` (`Lean.ofReduceBool`) and any `axiom`
   declared in Guard.

2. **The manifest.** `Guard.theorems` is the list `guard-worker --info` reports.
   On its own it is only a list of strings: deleting a theorem, or weakening one
   to `True`, leaves it unchanged and the axiom check green. So every advertised
   name must name a real declaration whose type is the matching
   `Guard.Spec.Safety` statement, and every statement in that module must be
   advertised. `no_exfiltration` pairs with `NoExfiltration`.
-/

open Lean

def standardAxioms : List Name := [``propext, ``Classical.choice, ``Quot.sound]

def isGuardModule (m : Name) : Bool :=
  m == `Guard || (`Guard).isPrefixOf m

/-- `no_exfiltration` → `NoExfiltration`. -/
def pascalOf (s : String) : String :=
  String.join ((s.splitOn "_").map fun w =>
    match w.toList with
    | [] => ""
    | c :: cs => String.ofList (c.toUpper :: cs))

/-- `NoExfiltration` → `no_exfiltration`. -/
def snakeOf (s : String) : String :=
  s.toList.foldl (fun acc c =>
    if c.isUpper && !acc.isEmpty then acc ++ "_" ++ c.toLower.toString
    else acc ++ c.toLower.toString) ""

/-- The strings in a `List String` literal, as it is stored in the environment. -/
partial def literalStrings : Expr → Option (List String)
  | .mdata _ e => literalStrings e
  | .app (.app (.app (.const ``List.cons _) _) (.lit (.strVal s))) rest =>
      (literalStrings rest).map (s :: ·)
  | .app (.const ``List.nil _) _ => some []
  | _ => none

/-- Every `Prop` stated in `Guard.Spec.Safety`, by its last name component. -/
def safetyProps (env : Environment) : List String := Id.run do
  let mut out := []
  for (name, info) in env.constants.map₁.toList do
    let some idx := env.getModuleIdxFor? name | continue
    let some mod := env.header.moduleNames[idx.toNat]? | continue
    unless mod == `Guard.Spec.Safety do continue
    if name.isInternal then continue
    unless info.type == .sort .zero do continue
    match name with
    | .str _ s => out := s :: out
    | _ => pure ()
  return out

/-- Checks `Guard.theorems` against the statements. Returns how many names it
read and what is wrong with them. -/
def checkManifest (env : Environment) : Nat × Array String := Id.run do
  let mut bad : Array String := #[]
  let some info := env.find? `Guard.theorems | return (0, #["Guard.theorems is missing"])
  let some value := info.value? | return (0, #["Guard.theorems has no value"])
  let some advertised := literalStrings value
    | return (0, #["Guard.theorems is not a literal list of strings"])
  let props := safetyProps env
  -- Without this, moving or renaming the module would leave the checks below
  -- with nothing to look at and nothing to say about it.
  if props.isEmpty then
    bad := bad.push "no statements found in Guard.Spec.Safety (has the module moved?)"
  unless advertised.length == advertised.eraseDups.length do
    bad := bad.push "Guard.theorems lists the same name more than once"
  for n in advertised do
    let decl := `Guard ++ Name.mkSimple n
    let prop := `Guard ++ Name.mkSimple (pascalOf n)
    -- The statement has to be one of the module's own. Without this the type
    -- check below is satisfied by a `Guard.X` defined anywhere, so moving a
    -- statement out of `Spec/Safety.lean` would take it out of review.
    unless props.contains (pascalOf n) do
      bad := bad.push s!"{prop} is advertised but is not stated in Guard.Spec.Safety"
    match env.find? decl with
    | none => bad := bad.push s!"{decl} is advertised by --info but does not exist"
    | some d =>
      unless d.type == .const prop [] do
        bad := bad.push s!"{decl} is advertised by --info but does not prove {prop}"
  for s in props do
    unless advertised.contains (snakeOf s) do
      bad := bad.push s!"Guard.{s} is a safety spec that --info does not advertise"
  return (advertised.length, bad)

/-- The `Guard` modules this binary was built alongside. Lake puts the binary in
`.lake/build/bin/` and the `.olean` files in `.lake/build/lib/lean/`, so they
can be found from the binary's own path. `lake exe` would also set `LEAN_PATH`,
but the checker shouldn't depend on being started that way. -/
def buildLib : IO (List System.FilePath) := do
  let app ← IO.appPath
  return match app.parent >>= (·.parent) with
    | some build => [build / "lib" / "lean"]
    | none => []

open Elab Command in
/-- Defines `compiledSysroot` as the Lean installation compiling this file. At run
time `findSysroot` would ask whichever `lean` elan picks in the current directory —
outside the project that is the default toolchain, whose standard library this
binary cannot read. -/
elab "define_compiled_sysroot" : command => do
  let root ← findSysroot
  let name := mkIdent `compiledSysroot
  elabCommand (← `(def $name : System.FilePath := $(Syntax.mkStrLit root.toString)))

define_compiled_sysroot

def main : IO UInt32 := do
  initSearchPath compiledSysroot (← buildLib)
  let env ← importModules #[{ module := `Guard }] {} (trustLevel := 1024)
  let mut checked := 0
  let mut failures : Array (Name × Array Name) := #[]
  for (name, _) in env.constants.map₁.toList do
    let some idx := env.getModuleIdxFor? name | continue
    let some mod := env.header.moduleNames[idx.toNat]? | continue
    unless isGuardModule mod do continue
    if name.isInternal then continue
    let (axs, _) ← (collectAxioms name : CoreM (Array Name)).toIO
      { fileName := "<check-axioms>", fileMap := default } { env }
    checked := checked + 1
    let bad := axs.filter (fun a => !standardAxioms.contains a)
    unless bad.isEmpty do
      failures := failures.push (name, bad)
  if checked == 0 then
    IO.eprintln "check-axioms: no Guard declarations found (is the library built?)"
    return 1
  for (name, bad) in failures do
    IO.eprintln s!"✗ {name} depends on {bad.toList}"
  let (advertised, drift) := checkManifest env
  for d in drift do
    IO.eprintln s!"✗ {d}"
  if !failures.isEmpty then
    IO.eprintln s!"check-axioms: {failures.size} of {checked} declarations use non-standard axioms"
    return 1
  if !drift.isEmpty then
    IO.eprintln s!"check-axioms: {drift.size} advertised theorems do not match their statements"
    return 1
  IO.println s!"✓ {checked} named Guard declarations checked (internals excluded): \
no sorry, standard axioms only"
  IO.println s!"✓ {advertised} advertised theorems match their Guard.Spec.Safety statements"
  return 0
