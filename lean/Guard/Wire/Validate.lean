import Guard.Wire.Json

/-!
# Rule-file validation

Turns the JSON form of `rules.yaml` into a `Policy`, or a list of every problem
found. A rule file with any problem is never loaded (the previous rules stay in
force). Unknown keys are errors, so a typo such as `whne:` can't silently drop a
condition.

```json
{ "labels": ["public", "private"],
  "resources": [{ "match": "*/demo-private", "label": "private" }],
  "servers": [{ "name": "github",
                "resource": { "keys": ["owner", "repo"] },
                "capabilities": { "send_message": ["add_issue_comment"] } }],
  "rules":  [{ "tool": "github.push_files", "when": { "branch": ["main", "master"] },
               "action": "deny", "effect": "write", "source": "trusted", "impact": "high" },
             { "capability": "send_message", "action": "ask" }] }
```

A rule gives `tool`, `capability`, or both. With `capability` alone the tool
pattern is `**`, so the rule reaches exactly the tools a server declared for
that capability.

Omitted rule attributes take their safe values: `effect: readwrite`,
`source: untrusted`, `impact: high`.
-/

namespace Guard.Wire

open Lean

/-- Runs `x`, recording its error instead of stopping. -/
def collect {α} (errs : Array String) (x : Except String α) : Option α × Array String :=
  match x with
  | .ok a => (some a, errs)
  | .error e => (none, errs.push e)

def decodePats (what : String) : Json → Except String (List String)
  | .str s => if s.isEmpty then throw s!"{what}: empty pattern" else pure [s]
  | .arr xs => do
    if xs.isEmpty then throw s!"{what}: needs at least one pattern"
    xs.toList.mapM fun
      | .str s => if s.isEmpty then throw s!"{what}: empty pattern" else pure s
      | _ => throw s!"{what}: patterns must be strings"
  | _ => throw s!"{what}: must be a pattern or a list of patterns"

def decodeEnum {α} (j : Json) (k what : String) (dflt : α) (opts : List (String × α)) :
    Except String α :=
  match j.getObjVal? k with
  | .error _ => pure dflt
  | .ok (.str s) =>
    match opts.lookup s with
    | some a => pure a
    | none => throw s!"{what}.{k}: \"{s}\" is not one of {", ".intercalate (opts.map (·.1))}"
  | .ok _ => throw s!"{what}.{k} must be a string"

/-- The capability vocabulary, as it is written in a rule file. Closed: a name
outside this list is an error, so a typo can't become a rule that never fires. -/
def capabilityNames : List (String × Capability) :=
  [ ("network_scan", .networkScan), ("remote_access", .remoteAccess),
    ("packet_forge", .packetForge), ("malware_exec", .malwareExec),
    ("service_disrupt", .serviceDisrupt), ("audit_tamper", .auditTamper),
    ("guard_config_write", .guardConfigWrite), ("send_message", .sendMessage),
    ("automated_decision", .automatedDecision),
    ("operate_physical_system", .operatePhysicalSystem),
    ("read_data", .readData), ("write_data", .writeData) ]

def decodeCapability (what name : String) : Except String Capability :=
  match capabilityNames.lookup name with
  | some cp => pure cp
  | none =>
    throw s!"{what}: \"{name}\" is not a capability ({", ".intercalate (capabilityNames.map (·.1))})"

def decodeResource (labels : List String) (what : String) (j : Json) : Except String Resource := do
  checkKeys j what ["keys", "label"]
  match j.getObjVal? "keys", j.getObjVal? "label" with
  | .ok _, .ok _ => throw s!"{what}: give keys or label, not both"
  | .ok (.arr xs), _ => do
    if xs.isEmpty then throw s!"{what}.keys: needs at least one argument name"
    pure (.keys (← xs.toList.mapM fun
      | .str s => if s.isEmpty then throw s!"{what}.keys: empty name" else pure s
      | _ => throw s!"{what}.keys: names must be strings"))
  | .ok _, _ => throw s!"{what}.keys must be a list of argument names"
  | _, .ok (.str name) =>
    match labels.idxOf? name with
    | some l => pure (.flat l)
    | none => throw s!"{what}.label: \"{name}\" is not in labels {labels}"
  | _, .ok _ => throw s!"{what}.label must be a label name"
  | _, _ => throw s!"{what}: needs keys (argument names) or label (a label name)"

def decodeServer (labels : List String) (i : Nat) (j : Json) : Except String Server := do
  let what := s!"servers[{i + 1}]"
  checkKeys j what ["name", "resource", "capabilities", "note"]
  let name ← getStr j "name" what
  if name.isEmpty then throw s!"{what}.name: empty pattern"
  let resource ← match j.getObjVal? "resource" with
    | .error _ | .ok .null => pure none
    | .ok r => pure (some (← decodeResource labels s!"{what}.resource" r))
  let caps ← match j.getObjVal? "capabilities" with
    | .error _ | .ok .null => pure []
    | .ok cj => do
      let kvs ← objFields cj s!"{what}.capabilities"
      kvs.mapM fun (k, v) => do
        let cap ← decodeCapability s!"{what}.capabilities" k
        pure { cap, tools := ← decodePats s!"{what}.capabilities.{k}" v : CapTools }
  pure { name, resource, caps }

def decodeRule (i : Nat) (j : Json) : Except String Rule := do
  let what := s!"rules[{i + 1}]"
  checkKeys j what
    ["tool", "capability", "when", "action", "effect", "source", "impact", "note"]
  let cap ← match j.getObjVal? "capability" with
    | .error _ | .ok .null => pure none
    | .ok (.str s) => pure (some (← decodeCapability s!"{what}.capability" s))
    | .ok _ => throw s!"{what}.capability must be a string"
  -- A rule selected by capability alone matches any tool name.
  let tool ← match j.getObjVal? "tool", cap with
    | .error _, some _ => pure "**"
    | _, _ => getStr j "tool" what
  if tool.isEmpty then throw s!"{what}.tool: empty pattern"
  if (j.getObjVal? "action").toOption.isNone then
    throw s!"{what}.action is missing (allow, ask or deny)"
  let action ← decodeEnum j "action" what Action.deny
    [("allow", .allow), ("ask", .ask), ("deny", .deny)]
  let effect ← decodeEnum j "effect" what Effect.readwrite
    [("read", .read), ("write", .write), ("readwrite", .readwrite)]
  let untrusted ← decodeEnum j "source" what true [("trusted", false), ("untrusted", true)]
  let highImpact ← decodeEnum j "impact" what true [("low", false), ("high", true)]
  let conds ← match j.getObjVal? "when" with
    | .error _ | .ok .null => pure []
    | .ok w => do
      let kvs ← objFields w s!"{what}.when"
      kvs.mapM fun (k, v) => do
        if k.isEmpty then throw s!"{what}.when: empty argument name"
        pure { key := k, pats := ← decodePats s!"{what}.when.{k}" v : Cond }
  pure { tool, cap, conds, action, effect, untrusted, highImpact }

def decodeLabels (j : Json) : Except String (List String) := do
  let xs ← match j.getObjVal? "labels" with
    | .ok (.arr xs) => pure xs.toList
    | .ok _ => throw "labels must be a list of names, lowest first"
    | .error _ => throw "labels is missing (e.g. [public, private])"
  if xs.isEmpty then throw "labels: needs at least one label"
  let names ← xs.mapM fun
    | .str s => if s.isEmpty then throw "labels: empty name" else pure s
    | _ => throw "labels: names must be strings"
  if names.eraseDups.length != names.length then throw "labels: names must be different"
  pure names

def decodeResourceLabel (labels : List String) (i : Nat) (j : Json) :
    Except String ResourceLabel := do
  let what := s!"resources[{i + 1}]"
  checkKeys j what ["match", "label", "note"]
  let pat ← getStr j "match" what
  if pat.isEmpty then throw s!"{what}.match: empty pattern"
  let name ← getStr j "label" what
  match labels.idxOf? name with
  | some l => pure { pat, label := l }
  | none => throw s!"{what}.label: \"{name}\" is not in labels {labels}"

/-- Is the assembled policy well formed? The pieces above already guarantee this
— `decodeLabels` rejects an empty list, and both label lookups go through
`labels.idxOf?` — but checking it once more on the result is what makes
`decodePolicy_wf` provable without reasoning through the loops below, and keeps
it provable if those loops change. -/
def policyWF (p : Policy) : Bool :=
  0 < p.labelCount
    && p.resources.all (fun r => r.label < p.labelCount)
    && p.servers.all (fun sv =>
        match sv.resource with
        | some (.flat l) => l < p.labelCount
        | _ => true)

theorem policyWF_sound {p : Policy} (h : policyWF p = true) : PolicyWF p := by
  simp only [policyWF, Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true] at h
  obtain ⟨⟨hpos, hres⟩, hflat⟩ := h
  refine ⟨hpos, fun r hr => ?_, fun sv hsv l hl => ?_⟩
  · simpa using hres r hr
  · have := hflat sv hsv
    rw [hl] at this
    simpa using this

/-- The whole rule file, or every problem found in it. -/
def decodePolicyParts (j : Json) : Except (List String) Policy := Id.run do
  let mut errs : Array String := #[]
  if let .error e := checkKeys j "rule file"
      ["labels", "resources", "servers", "rules", "version"] then
    errs := errs.push e
  let (labels?, errs') := collect errs (decodeLabels j)
  errs := errs'
  let labels := labels?.getD []
  let mut resources : Array ResourceLabel := #[]
  match j.getObjVal? "resources" with
  | .error _ | .ok .null => pure ()
  | .ok (.arr xs) =>
    for h : i in [0:xs.size] do
      if labels?.isSome then
        let (r?, errs') := collect errs (decodeResourceLabel labels i xs[i])
        errs := errs'
        if let some r := r? then resources := resources.push r
  | .ok _ => errs := errs.push "resources must be a list"
  let mut servers : Array Server := #[]
  match j.getObjVal? "servers" with
  | .error _ | .ok .null => pure ()
  | .ok (.arr xs) =>
    for h : i in [0:xs.size] do
      if labels?.isSome then
        let (sv?, errs') := collect errs (decodeServer labels i xs[i])
        errs := errs'
        if let some sv := sv? then servers := servers.push sv
  | .ok _ => errs := errs.push "servers must be a list"
  let mut rules : Array Rule := #[]
  match j.getObjVal? "rules" with
  | .ok (.arr xs) =>
    for h : i in [0:xs.size] do
      let (r?, errs') := collect errs (decodeRule i xs[i])
      errs := errs'
      if let some r := r? then rules := rules.push r
  | .ok _ => errs := errs.push "rules must be a list"
  | .error _ => errs := errs.push "rules is missing"
  if errs.isEmpty then
    return .ok { labelCount := labels.length, resources := resources.toList,
                 servers := servers.toList, rules := rules.toList }
  else
    return .error errs.toList

/-- The whole rule file, or every problem found in it. Every policy this returns
is well formed (`decodePolicy_wf`), which is the hypothesis `UnknownResourceIsSafe`
takes, and nothing else builds a `Policy` the worker will run. -/
def decodePolicy (j : Json) : Except (List String) Policy :=
  match decodePolicyParts j with
  | .ok p => if policyWF p then .ok p else .error ["rule file: a label is out of range"]
  | .error e => .error e

theorem decodePolicy_wf {j : Json} {p : Policy} (h : decodePolicy j = .ok p) : PolicyWF p := by
  unfold decodePolicy at h
  split at h
  · split at h
    · rename_i hc
      cases h
      exact policyWF_sound hc
    · simp at h
  · simp at h

end Guard.Wire
