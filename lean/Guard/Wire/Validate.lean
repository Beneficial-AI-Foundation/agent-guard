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

/-- `throw` on `Except` is `Except.error`. Stated so `simp` can see it: the
lemmas below reason about which branch of a decoder returned. -/
theorem throw_eq_error {ε α} (e : ε) : (throw e : Except ε α) = Except.error e := rfl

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

def decodeCaps (what : String) (j : Json) : Except String (List CapTools) := do
  match j.getObjVal? "capabilities" with
  | .error _ | .ok .null => pure []
  | .ok cj => do
    let kvs ← objFields cj s!"{what}.capabilities"
    kvs.mapM fun (k, v) => do
      let cap ← decodeCapability s!"{what}.capabilities" k
      pure { cap, tools := ← decodePats s!"{what}.capabilities.{k}" v : CapTools }

/-- The resource a server declares, if any. Split out and written with explicit
matches so `decodeServer_flat_lt` can see where a flat label came from. -/
def decodeServerResource (labels : List String) (what : String) (j : Json) :
    Except String (Option Resource) :=
  match j.getObjVal? "resource" with
  | .error _ => .ok none
  | .ok .null => .ok none
  | .ok r =>
    match decodeResource labels s!"{what}.resource" r with
    | .error e => .error e
    | .ok res => .ok (some res)

def decodeServer (labels : List String) (i : Nat) (j : Json) : Except String Server :=
  let what := s!"servers[{i + 1}]"
  match checkKeys j what ["name", "resource", "capabilities", "note"] with
  | .error e => .error e
  | .ok _ =>
    match getStr j "name" what with
    | .error e => .error e
    | .ok name =>
      if name.isEmpty then .error s!"{what}.name: empty pattern"
      else
        match decodeServerResource labels what j with
        | .error e => .error e
        | .ok resource =>
          match decodeCaps what j with
          | .error e => .error e
          | .ok caps => .ok { name, resource, caps }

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

/-- Decode every element, keeping what worked and every problem found, both in
the order they appear. Structural recursion, so the lemmas below can see through
it — which a `for` loop over a `Std.Range` with a mutable accumulator cannot. -/
def decodeFrom {α} (f : Nat → Json → Except String α) :
    Nat → List Json → List α × List String
  | _, [] => ([], [])
  | i, x :: xs =>
    let rest := decodeFrom f (i + 1) xs
    match f i x with
    | .ok a => (a :: rest.1, rest.2)
    | .error e => (rest.1, e :: rest.2)

/-- Everything `decodeFrom` keeps was decoded successfully from something. -/
theorem decodeFrom_mem {α} {f : Nat → Json → Except String α} (a : α) :
    ∀ (i : Nat) (xs : List Json), a ∈ (decodeFrom f i xs).1 → ∃ k x, f k x = .ok a := by
  intro i xs
  induction xs generalizing i with
  | nil => intro h; simp [decodeFrom] at h
  | cons x xs ih =>
    intro h
    simp only [decodeFrom] at h
    cases hb : f i x with
    | ok b =>
      rw [hb] at h
      simp only at h
      rcases List.mem_cons.mp h with rfl | h'
      · exact ⟨i, x, hb⟩
      · exact ih (i + 1) h'
    | error e =>
      rw [hb] at h
      simp only at h
      exact ih (i + 1) h

/-- Written with explicit matches rather than `do`, so `decodeLabels_nonempty`
can see which branch returned the list. -/
def decodeLabels (j : Json) : Except String (List String) :=
  match j.getObjVal? "labels" with
  | .error _ => .error "labels is missing (e.g. [public, private])"
  | .ok (.arr xs) =>
    match xs.toList.mapM (fun j : Json =>
      match j with
      | .str s =>
        if s.isEmpty then Except.error "labels: empty name" else Except.ok s
      | _ => Except.error "labels: names must be strings") with
    | .error e => .error e
    | .ok names =>
      if names.isEmpty then .error "labels: needs at least one label"
      else if names.eraseDups.length != names.length then
        .error "labels: names must be different"
      else .ok names
  | .ok _ => .error "labels must be a list of names, lowest first"

/-- An index `idxOf?` found is an index into the list. -/
theorem idxOf?_lt {α} [BEq α] :
    ∀ (l : List α) (a : α) (i : Nat), l.idxOf? a = some i → i < l.length := by
  intro l
  induction l with
  | nil => intro a i h; simp [List.idxOf?] at h
  | cons x xs ih =>
    intro a i h
    simp only [List.idxOf?, List.findIdx?_cons] at h
    split at h
    · cases h; simp
    · obtain ⟨k, hk, rfl⟩ := Option.map_eq_some_iff.mp h
      have := ih a k (by simpa [List.idxOf?] using hk)
      simp only [List.length_cons]
      omega

/-- Every label `decodeLabels` returns is one the rule file listed, and there is
at least one of them. -/
theorem decodeLabels_nonempty {j : Json} {ns : List String}
    (h : decodeLabels j = .ok ns) : 0 < ns.length := by
  unfold decodeLabels at h
  split at h
  · simp at h
  · split at h
    · simp at h
    · rename_i names _
      split at h
      · simp at h
      · split at h
        · simp at h
        · cases h
          rename_i hne _
          simpa [List.isEmpty_iff, List.length_pos_iff] using hne
  · simp at h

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

/-! ## Every policy the worker runs is well formed

`UnknownResourceIsSafe` is stated for a `PolicyWF` policy. These say that is not
an extra assumption: a policy only reaches the worker by being decoded here, and
what this decoder returns is well formed. -/

/-- A `resources` entry names a label the rule file listed. -/
theorem decodeResourceLabel_lt {labels : List String} {i : Nat} {j : Json}
    {r : ResourceLabel} (h : decodeResourceLabel labels i j = .ok r) :
    r.label < labels.length := by
  unfold decodeResourceLabel at h
  simp only [bind, Except.bind, pure, Except.pure, throw_eq_error] at h
  repeat (all_goals (first | (split at h) | cases h | simp_all))
  all_goals (rename_i hidx; exact idxOf?_lt _ _ _ hidx)

/-- So does a flat connection. -/
theorem decodeResource_flat_lt {labels : List String} {what : String} {j : Json} {l : Label}
    (h : decodeResource labels what j = .ok (.flat l)) : l < labels.length := by
  unfold decodeResource at h
  simp only [bind, Except.bind, pure, Except.pure, throw_eq_error] at h
  repeat (all_goals (first | (split at h) | cases h | simp_all))
  all_goals (rename_i hidx; exact idxOf?_lt _ _ _ hidx)

/-- And a server carries only such a resource. -/
theorem decodeServerResource_flat_lt {labels : List String} {what : String} {j : Json}
    {res : Option Resource} {l : Label}
    (h : decodeServerResource labels what j = .ok res) (hr : res = some (.flat l)) :
    l < labels.length := by
  unfold decodeServerResource at h
  repeat (all_goals (first | (split at h) | cases h | simp_all))
  exact decodeResource_flat_lt (by assumption)

theorem decodeServer_flat_lt {labels : List String} {i : Nat} {j : Json} {sv : Server}
    {l : Label} (h : decodeServer labels i j = .ok sv)
    (hr : sv.resource = some (.flat l)) : l < labels.length := by
  unfold decodeServer at h
  repeat (all_goals (first | (split at h) | cases h | simp_all))
  all_goals (apply decodeServerResource_flat_lt <;> first | assumption | rfl)

/-! ### Assembling the policy

Each section is its own definition over `decodeFrom` rather than a `for` loop
with a mutable accumulator, so the lemmas below can see that a decoded value
came from a successful decode. Error order is unchanged: bad keys, then labels,
then resources, servers and rules in the order they appear. -/

def decodeResources (labels : List String) (j : Json) : List ResourceLabel × List String :=
  match j.getObjVal? "resources" with
  | .error _ => ([], [])
  | .ok .null => ([], [])
  | .ok (.arr xs) => decodeFrom (decodeResourceLabel labels) 0 xs.toList
  | .ok _ => ([], ["resources must be a list"])

def decodeServers (labels : List String) (j : Json) : List Server × List String :=
  match j.getObjVal? "servers" with
  | .error _ => ([], [])
  | .ok .null => ([], [])
  | .ok (.arr xs) => decodeFrom (decodeServer labels) 0 xs.toList
  | .ok _ => ([], ["servers must be a list"])

def decodeRules (j : Json) : List Rule × List String :=
  match j.getObjVal? "rules" with
  | .ok (.arr xs) => decodeFrom decodeRule 0 xs.toList
  | .ok _ => ([], ["rules must be a list"])
  | .error _ => ([], ["rules is missing"])

theorem decodeResources_mem {labels j} {r : ResourceLabel}
    (h : r ∈ (decodeResources labels j).1) :
    ∃ k x, decodeResourceLabel labels k x = .ok r := by
  unfold decodeResources at h
  split at h
  · simp at h
  · simp at h
  · exact decodeFrom_mem r 0 _ h
  · simp at h

theorem decodeServers_mem {labels j} {sv : Server}
    (h : sv ∈ (decodeServers labels j).1) :
    ∃ k x, decodeServer labels k x = .ok sv := by
  unfold decodeServers at h
  split at h
  · simp at h
  · simp at h
  · exact decodeFrom_mem sv 0 _ h
  · simp at h

/-- The whole rule file, or every problem found in it.

Decoding the labels first is what makes the rest meaningful: without them no
resource or connection can name one, so those sections are skipped rather than
reported twice. Error order is unchanged — bad keys, then labels, then
resources, servers and rules in the order they appear. -/
def decodePolicy (j : Json) : Except (List String) Policy :=
  let keyErrs := match checkKeys j "rule file"
      ["labels", "resources", "servers", "rules", "version"] with
    | .error e => [e]
    | .ok _ => []
  let (rules, ruleErrs) := decodeRules j
  match decodeLabels j with
  | .error e => .error (keyErrs ++ [e] ++ ruleErrs)
  | .ok ns =>
    let (resources, resErrs) := decodeResources ns j
    let (servers, svErrs) := decodeServers ns j
    match keyErrs ++ resErrs ++ svErrs ++ ruleErrs with
    | [] => .ok { labelCount := ns.length, resources, servers, rules }
    | errs => .error errs

/-- **Every policy the worker runs is well formed.** `UnknownResourceIsSafe` is
stated for a `PolicyWF` policy; this says that costs nothing, because a `Policy`
only reaches the worker by being decoded here. -/
theorem decodePolicy_wf {j : Json} {p : Policy} (h : decodePolicy j = .ok p) :
    PolicyWF p := by
  simp only [decodePolicy] at h
  split at h
  · simp at h
  · rename_i ns hns
    split at h
    · cases h
      refine ⟨decodeLabels_nonempty hns, fun r hr => ?_, fun sv hsv l hl => ?_⟩
      · obtain ⟨k, x, hk⟩ := decodeResources_mem hr
        exact decodeResourceLabel_lt hk
      · obtain ⟨k, x, hk⟩ := decodeServers_mem hsv
        exact decodeServer_flat_lt hk hl
    · simp at h

end Guard.Wire
