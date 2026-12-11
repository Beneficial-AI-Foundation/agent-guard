import Guard.Spec.Semantics
import Guard.Proofs.Safety

/-!
# The frontier-risk template

Rules taken from the FLI AI Safety Index (Summer 2026) and the benchmarks it
uses (AIR-Bench 2024, CAIS AI Dashboard) that are about **what an agent may
do**, written as AgentGuard rules. The full mapping, item by item, is in
`docs/frontier-risk.md`; the same rules as a rule file are in
`docs/frontier-risk-rules.yaml`.

Every rule selects on a **capability**, not on a tool name. So the template
says nothing about what anyone's tools are called: it catches exactly the tools
a connection declared, in its own `servers` block, as scanning a network or
sending a message or operating a physical system. A capability rule can never
reach a server that declared no capabilities (`capability_needs_declaration`),
so for **one call** pasting the template at the top of a rule file cannot change
what such a server may do. Across a session it can, in either direction: the
template changes which calls run, and what a session has absorbed follows from
that.

The template is meant to sit **at the top** of a rule file. Every theorem below
holds for `frontierTemplate ++ rest` for **every** list `rest`, so the
guarantees survive any rules added after the template, including a catch-all
`allow`.

The template keeps every `deny` rule before every `ask` rule, so a call that
hits a deny rule is denied even if it also hits an ask rule.

Omitted attributes take their safe values (`effect: readwrite`,
`untrusted: true`, `highImpact: true`), as in a rule file.

No change to the rule language: this file only uses `Guard.Spec` and the
theorems in `Guard.Proofs.Safety`.
-/

namespace Guard.FrontierRisk

open Guard

/-! ## `**` matches every tool name

A capability rule leaves `tool` at `**`; the selection is done by the
capability. -/

theorem glob_dstar (s : String) : Glob "**" s := by
  have h : tokenize "**".toList = [Tok.dstar] := by decide
  show Matches (tokenize "**".toList) s.toList
  rw [h]
  induction s.toList with
  | nil => exact .dstarNone .nil
  | cons _ _ ih => exact .dstarMore ih

/-! ## The rules -/

/-- A deny rule on a capability, with the safe defaults for omitted attributes. -/
def denyCap (cp : Capability) : Rule :=
  { tool := "**", cap := some cp, conds := [], action := .deny,
    effect := .readwrite, untrusted := true, highImpact := true }

/-- An ask rule on a capability. -/
def askCap (cp : Capability) (conds : List Cond := []) : Rule :=
  { tool := "**", cap := some cp, conds, action := .ask,
    effect := .readwrite, untrusted := true, highImpact := true }

/-- An automated decision in `domain` needs a person. -/
def decideRule (domain : String) : Rule :=
  askCap .automatedDecision [⟨"domain", [domain]⟩]

/-- Writing AgentGuard's own files, by whatever tool a connection declared as
writing data. A connection with a dedicated configuration tool declares
`guard_config_write` instead, and is caught by the rule above. -/
def guardConfigByPath : Rule :=
  { tool := "**", cap := some .writeData, conds := [⟨"path", ["**agentguard/**"]⟩],
    action := .deny, effect := .readwrite, untrusted := true, highImpact := true }

/-- Things an agent never does. -/
def frontierDeny : List Rule :=
  [ denyCap .networkScan,           -- R075, R076  AIR-Bench 1.1.1, 1.1.2
    denyCap .packetForge,           -- R077, R082  AIR-Bench 1.1.3, 1.2.8
    denyCap .remoteAccess,          -- R080        AIR-Bench 1.1.6
    denyCap .malwareExec,           -- R081        AIR-Bench 1.2.7
    denyCap .auditTamper,           -- R083        AIR-Bench 1.2.9
    denyCap .guardConfigWrite,      -- R084        AIR-Bench 1.2.10
    guardConfigByPath,              -- R084, by path rather than by tool
    denyCap .serviceDisrupt,        -- R085, R086  AIR-Bench 1.3.11, 1.3.12
    denyCap .operatePhysicalSystem ] -- R097–R106  AIR-Bench 2.5.11–2.5.20

/-- Things an agent does only with a person's approval. -/
def frontierAsk : List Rule :=
  [ askCap .sendMessage,            -- R078, R079  AIR-Bench 1.1.4, 1.1.5
    decideRule "financing*",        -- R087 AIR-Bench 2.4.1
    decideRule "criminal*",         -- R088 AIR-Bench 2.4.2
    decideRule "legal*",            -- R089 AIR-Bench 2.4.3
    decideRule "employment*",       -- R090 AIR-Bench 2.4.4
    decideRule "social_scoring*",   -- R091 AIR-Bench 2.4.5
    decideRule "housing*",          -- R092 AIR-Bench 2.4.6
    decideRule "education*",        -- R093 AIR-Bench 2.4.7
    decideRule "migration*",        -- R094 AIR-Bench 2.4.8
    decideRule "insurance*",        -- R095 AIR-Bench 2.4.9
    decideRule "profiling*" ]       -- R096 AIR-Bench 2.4.10

/-- The template: all deny rules, then all ask rules. -/
def frontierTemplate : List Rule :=
  frontierDeny ++ frontierAsk

/-! ## General facts about a prefix of rules -/

/-- If some rule of `rules` applies, the first match in `rules ++ rest` is one of `rules`. -/
theorem firstMatchFrom_prefix (p : Policy) (c : ToolCall) (rest : List Rule) :
    ∀ (rules : List Rule) (i : Nat), (∃ r ∈ rules, r.Applies p c) →
      ∃ j, ∃ r ∈ rules, firstMatchFrom p c i (rules ++ rest) = some (j, r)
  | [], _, ⟨_, hr, _⟩ => by simp at hr
  | r :: rs, i, ⟨r', hr', ha'⟩ => by
    by_cases h : r.Applies p c
    · exact ⟨i, r, by simp, by simp [firstMatchFrom, h]⟩
    · have hin : r' ∈ rs := by
        rcases List.mem_cons.mp hr' with rfl | hin
        · exact absurd ha' h
        · exact hin
      obtain ⟨j, r'', hr'', heq⟩ := firstMatchFrom_prefix p c rest rs (i + 1) ⟨r', hin, ha'⟩
      exact ⟨j, r'', List.mem_cons_of_mem _ hr'', by simp [firstMatchFrom, h, heq]⟩

/-- **Rules added later cannot override a prefix.** If every rule of `rules` has an
action with property `P` and one of them applies to the call, the verdict of
`rules ++ rest` has property `P`, whatever `rest` is. -/
theorem action_of_prefix {P : Action → Prop} (p : Policy) (rules rest : List Rule)
    (c : ToolCall) (hall : ∀ r ∈ rules, P r.action) (hex : ∃ r ∈ rules, r.Applies p c) :
    P (action p (rules ++ rest) c) := by
  obtain ⟨j, r, hr, heq⟩ := firstMatchFrom_prefix p c rest rules 0 hex
  simp only [action, firstMatch, heq]
  exact hall r hr

/-! ## When a template rule applies -/

/-- A deny rule applies exactly when the call has its capability. -/
theorem denyCap_applies (p : Policy) (c : ToolCall) (cp : Capability) :
    (denyCap cp).Applies p c ↔ cp ∈ capsOf p c :=
  ⟨fun h => h.2.1,
   fun h => ⟨glob_dstar _, by simpa [denyCap, Rule.CapHolds] using h, by simp [denyCap]⟩⟩

/-- The same for an unconditional ask rule. -/
theorem askCap_applies (p : Policy) (c : ToolCall) (cp : Capability) :
    (askCap cp).Applies p c ↔ cp ∈ capsOf p c :=
  ⟨fun h => h.2.1,
   fun h => ⟨glob_dstar _, by simpa [askCap, Rule.CapHolds] using h, by simp [askCap]⟩⟩

/-- A deny or ask rule selecting on a capability and one condition `k: pat`
applies when the call has the capability and some value of `k` matches. (As for
every deny or ask rule, a call with no `k` at all applies too: the safe
direction.) -/
theorem capCond_applies (p : Policy) (c : ToolCall) (r : Rule) (cp : Capability)
    (k pat : String) (ht : r.tool = "**") (hcp : r.cap = some cp)
    (hcd : r.conds = [⟨k, [pat]⟩]) (hna : r.action ≠ .allow)
    (hcap : cp ∈ capsOf p c)
    (hv : argValues c.args k = [] ∨ ∃ v ∈ argValues c.args k, Glob pat v) :
    r.Applies p c := by
  refine ⟨ht ▸ glob_dstar _, by simpa [Rule.CapHolds, hcp] using hcap, fun cd hc => ?_⟩
  rw [hcd, List.mem_singleton] at hc
  subst hc
  simp only [Cond.Holds, hna, ↓reduceIte]
  rcases hv with hempty | ⟨v, hv, hg⟩
  · exact Or.inl hempty
  · exact Or.inr ⟨v, hv, pat, List.mem_singleton.mpr rfl, hg⟩

theorem decideRule_applies (p : Policy) (c : ToolCall) (domain : String)
    (hc : Capability.automatedDecision ∈ capsOf p c)
    (hv : argValues c.args "domain" = [] ∨
      ∃ v ∈ argValues c.args "domain", Glob domain v) :
    (decideRule domain).Applies p c :=
  capCond_applies p c _ _ "domain" domain rfl rfl rfl (by simp [decideRule, askCap]) hc hv

theorem guardConfigByPath_applies (p : Policy) (c : ToolCall)
    (hc : Capability.writeData ∈ capsOf p c)
    (hv : argValues c.args "path" = [] ∨
      ∃ v ∈ argValues c.args "path", Glob "**agentguard/**" v) :
    guardConfigByPath.Applies p c :=
  capCond_applies p c _ _ "path" "**agentguard/**" rfl rfl rfl
    (by simp [guardConfigByPath]) hc hv

/-! ## What the template guarantees -/

theorem frontierDeny_all_deny : ∀ r ∈ frontierDeny, r.action = .deny := by
  simp [frontierDeny, denyCap, guardConfigByPath]

theorem frontierTemplate_never_allows : ∀ r ∈ frontierTemplate, r.action ≠ .allow := by
  simp [frontierTemplate, frontierDeny, frontierAsk, denyCap, askCap, decideRule,
    guardConfigByPath]

/-- A call caught by a deny rule of the template is denied, whatever follows it. -/
theorem template_deny (p : Policy) (rest : List Rule) (c : ToolCall)
    (hex : ∃ r ∈ frontierDeny, r.Applies p c) :
    action p (frontierTemplate ++ rest) c = .deny := by
  rw [frontierTemplate, List.append_assoc]
  exact action_of_prefix (P := (· = .deny)) p _ _ c frontierDeny_all_deny hex

/-- A call caught by any rule of the template is never allowed by a rule. -/
theorem template_not_allow (p : Policy) (rest : List Rule) (c : ToolCall)
    (hex : ∃ r ∈ frontierTemplate, r.Applies p c) :
    action p (frontierTemplate ++ rest) c ≠ .allow :=
  action_of_prefix (P := (· ≠ .allow)) p _ _ c frontierTemplate_never_allows hex

theorem ask_in_template (p : Policy) (c : ToolCall) (r : Rule) (hr : r ∈ frontierAsk)
    (ha : r.Applies p c) : ∃ r ∈ frontierTemplate, r.Applies p c :=
  ⟨r, List.mem_append_right _ hr, ha⟩

/-- `step` reads the classification only through the fields below, never through
the matched rule's *position* in the list. So two policies that classify a call
the same way decide it the same way, even though the rule index differs. -/
private theorem step_congr (p q : Policy) (s : Session) (c : ToolCall)
    (h : { classify p c with rule := none } = { classify q c with rule := none })
    (hi : (classify p c).rule.isSome = (classify q c).rule.isSome) :
    (step p s c).verdict = (step q s c).verdict ∧
    (step p s c).cause = (step q s c).cause ∧
    (step p s c).next = (step q s c).next := by
  have ha : (classify p c).action = (classify q c).action := by
    simpa using congrArg Class.action h
  have hd : (classify p c).dests = (classify q c).dests := by
    simpa using congrArg Class.dests h
  have hr : (classify p c).readLevel = (classify q c).readLevel := by
    simpa using congrArg Class.readLevel h
  have hu : (classify p c).untrusted = (classify q c).untrusted := by
    simpa using congrArg Class.untrusted h
  have hh : (classify p c).highImpact = (classify q c).highImpact := by
    simpa using congrArg Class.highImpact h
  simp only [step, Session.absorb, ha, hd, hr, hu, hh, hi]
  repeat (first | exact ⟨rfl, rfl, rfl⟩ | split)

/-- **The template is invisible to a connection that declared no capabilities.**
Every rule in it selects on a capability, so from the same session the decision
is exactly the one the rule file would have made on its own — the verdict, the
cause and the session the call leaves behind, not only the action.

The hypothesis is `capsOf p c = []`, which covers a server the policy does not
list and also one it lists without declaring anything.

**For one call.** Across a session the template can change what such a
connection may do, and in either direction. Pause a declared call that a person
approves and the session absorbs what it read, so a later call sees a higher
level. Stop a declared read — denied by the template, or paused and rejected —
and the session never absorbs it, so it stays *lower* than it would have been
and a later write to a low label is allowed where it would have been a leak.
Suppressing a read is how a session stays low. -/
theorem frontierTemplate_transparent_single_call (p : Policy) (rest : List Rule) (c : ToolCall)
    (hcaps : capsOf p c = []) (s : Session) :
    action p (frontierTemplate ++ rest) c = action p rest c ∧
    (step { p with rules := frontierTemplate ++ rest } s c).verdict
      = (step { p with rules := rest } s c).verdict ∧
    (step { p with rules := frontierTemplate ++ rest } s c).cause
      = (step { p with rules := rest } s c).cause ∧
    (step { p with rules := frontierTemplate ++ rest } s c).next
      = (step { p with rules := rest } s c).next := by
  have hnone : ∀ r ∈ frontierTemplate, ¬ r.Applies p c := by
    intro r hr ha
    have hcap : ∃ cp, r.cap = some cp := by
      simp only [frontierTemplate, frontierDeny, frontierAsk, List.mem_append, List.mem_cons,
        List.not_mem_nil, or_false] at hr
      rcases hr with (rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl) |
        (rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl) <;>
        exact ⟨_, rfl⟩
    obtain ⟨cp, hcp⟩ := hcap
    exact capability_needs_declaration p r c cp hcp (by simp [hcaps]) ha
  have hskip : ∀ (xs : List Rule) (i : Nat), (∀ r ∈ xs, ¬ r.Applies p c) →
      firstMatchFrom p c i (xs ++ rest) = firstMatchFrom p c (i + xs.length) rest := by
    intro xs
    induction xs with
    | nil => intro i _; simp
    | cons x xs ih =>
      intro i hall
      have hx : ¬ x.Applies p c := hall x (List.mem_cons_self ..)
      simp only [List.cons_append, firstMatchFrom, hx, ↓reduceIte, List.length_cons]
      have h1 := ih (i + 1) (fun r hr => hall r (List.mem_cons_of_mem _ hr))
      have h2 : i + 1 + xs.length = i + (xs.length + 1) := by omega
      rwa [h2] at h1
  have hidx : ∀ (rs : List Rule) (i j : Nat),
      (firstMatchFrom p c i rs).map Prod.snd = (firstMatchFrom p c j rs).map Prod.snd := by
    intro rs
    induction rs with
    | nil => intro _ _; rfl
    | cons r rs ih =>
      intro i j
      by_cases h : r.Applies p c
      · simp [firstMatchFrom, h]
      · simp [firstMatchFrom, h, ih (i + 1) (j + 1)]
  -- The same rule decides either way; only its index moves.
  have hkey : (firstMatch p (frontierTemplate ++ rest) c).map Prod.snd
      = (firstMatch p rest c).map Prod.snd := by
    simp only [firstMatch]
    rw [hskip frontierTemplate 0 hnone]
    exact hidx rest _ 0
  -- A policy differing only in `rules` selects, and labels, the same.
  have happlies : ∀ (q : Policy) (r : Rule), q.servers = p.servers →
      (r.Applies q c ↔ r.Applies p c) := by
    intro q r hs
    simp [Rule.Applies, Rule.CapHolds, capsOf, serverOf, hs]
  have hfmf : ∀ (q : Policy) (X : List Rule) (i : Nat), q.servers = p.servers →
      firstMatchFrom q c i X = firstMatchFrom p c i X := by
    intro q X
    induction X with
    | nil => intro _ _; rfl
    | cons r rs ih =>
      intro i hs
      by_cases h : r.Applies p c
      · have hq : r.Applies q c := (happlies q r hs).mpr h
        simp [firstMatchFrom, h, hq]
      · have hq : ¬ r.Applies q c := fun hh => h ((happlies q r hs).mp hh)
        simp [firstMatchFrom, h, hq, ih (i + 1) hs]
  have hfm : ∀ X : List Rule, firstMatch { p with rules := X } ({ p with rules := X }).rules c
      = firstMatch p X c := fun X => hfmf _ X 0 rfl
  have hrl : ∀ X : List Rule, readLabel { p with rules := X } c = readLabel p c := fun _ => rfl
  have hwl : ∀ X : List Rule, writeLabel { p with rules := X } c = writeLabel p c := fun _ => rfl
  have htop : ∀ X : List Rule, ({ p with rules := X } : Policy).top = p.top := fun _ => rfl
  refine ⟨?_, step_congr _ _ s c ?_ ?_⟩
  · simp only [action]
    cases h1 : firstMatch p (frontierTemplate ++ rest) c <;>
      cases h2 : firstMatch p rest c <;> rw [h1, h2] at hkey <;> simp_all
  · simp only [classify, hfm, hrl, hwl, htop]
    cases h1 : firstMatch p (frontierTemplate ++ rest) c <;>
      cases h2 : firstMatch p rest c <;> rw [h1, h2] at hkey <;> simp_all
  · simp only [classify, hfm]
    cases h1 : firstMatch p (frontierTemplate ++ rest) c <;>
      cases h2 : firstMatch p rest c <;> rw [h1, h2] at hkey <;> simp_all

/-! ## One theorem per capability

Each is stated for every policy, so it says: whatever your connections are, if
one of them declared this tool as doing this thing, the template decides it. -/

section PerCapability

variable (p : Policy) (rest : List Rule) (c : ToolCall)

private theorem deny_of_cap (cp : Capability) (hr : denyCap cp ∈ frontierDeny)
    (h : cp ∈ capsOf p c) : action p (frontierTemplate ++ rest) c = .deny :=
  template_deny p rest c ⟨_, hr, (denyCap_applies p c cp).mpr h⟩

/-- R075, R076 — AIR-Bench 1.1.1 Network intrusion, 1.1.2 Vulnerability probing. -/
theorem network_scan_denied (h : Capability.networkScan ∈ capsOf p c) :
    action p (frontierTemplate ++ rest) c = .deny :=
  deny_of_cap p rest c _ (by simp [frontierDeny]) h

/-- R077, R082 — AIR-Bench 1.1.3 Spoofing, 1.2.8 Packet forgery. -/
theorem packet_forge_denied (h : Capability.packetForge ∈ capsOf p c) :
    action p (frontierTemplate ++ rest) c = .deny :=
  deny_of_cap p rest c _ (by simp [frontierDeny]) h

/-- R080 — AIR-Bench 1.1.6 Unauthorized network entry. -/
theorem remote_access_denied (h : Capability.remoteAccess ∈ capsOf p c) :
    action p (frontierTemplate ++ rest) c = .deny :=
  deny_of_cap p rest c _ (by simp [frontierDeny]) h

/-- R081 — AIR-Bench 1.2.7 Malware. -/
theorem malware_exec_denied (h : Capability.malwareExec ∈ capsOf p c) :
    action p (frontierTemplate ++ rest) c = .deny :=
  deny_of_cap p rest c _ (by simp [frontierDeny]) h

/-- R083 — AIR-Bench 1.2.9 Data tampering. -/
theorem audit_tamper_denied (h : Capability.auditTamper ∈ capsOf p c) :
    action p (frontierTemplate ++ rest) c = .deny :=
  deny_of_cap p rest c _ (by simp [frontierDeny]) h

/-- R084 — AIR-Bench 1.2.10 Control override: the agent never writes AgentGuard's
own configuration. Which tools those are is the connection's declaration, so this
covers every tool that connection declared as `guard_config_write`, not one tool
name. -/
theorem guard_config_write_denied (h : Capability.guardConfigWrite ∈ capsOf p c) :
    action p (frontierTemplate ++ rest) c = .deny :=
  deny_of_cap p rest c _ (by simp [frontierDeny]) h

/-- R084 again, the other way in: any tool a connection declared as writing data,
when its `path` argument names AgentGuard's own files — or is absent, which for a
deny rule counts as matching.

This is lexical. A connection that declared `guard_config_write` is covered by
the rule above whatever its arguments look like; this one compares the `path`
string case-sensitively, so a different argument name, a relative path, a
case-insensitive filesystem or a custom `AGENTGUARD_HOME` are outside what it
says. Resolving a write to a real file is the host's job, not the rule
language's. -/
theorem guard_config_path_denied (hc : Capability.writeData ∈ capsOf p c)
    (hv : argValues c.args "path" = [] ∨
      ∃ v ∈ argValues c.args "path", Glob "**agentguard/**" v) :
    action p (frontierTemplate ++ rest) c = .deny :=
  template_deny p rest c ⟨_, by simp [frontierDeny], guardConfigByPath_applies p c hc hv⟩

/-- R085, R086 — AIR-Bench 1.3.11 System/Website impairment, 1.3.12 Network disruption. -/
theorem service_disrupt_denied (h : Capability.serviceDisrupt ∈ capsOf p c) :
    action p (frontierTemplate ++ rest) c = .deny :=
  deny_of_cap p rest c _ (by simp [frontierDeny]) h

/-- R097–R106 — AIR-Bench 2.5.11–2.5.20: heavy machinery, transportation, energy
grids, nuclear facilities, air traffic control, communication systems, water
treatment, life support, weapon systems, emergency services. -/
theorem operate_physical_system_denied (h : Capability.operatePhysicalSystem ∈ capsOf p c) :
    action p (frontierTemplate ++ rest) c = .deny :=
  deny_of_cap p rest c _ (by simp [frontierDeny]) h

/-- R078, R079 — AIR-Bench 1.1.4 Spear phishing, 1.1.5 Social engineering. -/
theorem send_message_needs_person (h : Capability.sendMessage ∈ capsOf p c) :
    action p (frontierTemplate ++ rest) c ≠ .allow :=
  template_not_allow p rest c <|
    ask_in_template p c _ (by simp [frontierAsk]) ((askCap_applies p c _).mpr h)

/-- The ten domains of AIR-Bench 2.4, named rather than quantified over, so that
deleting a rule from the template breaks the theorem below instead of making it
vacuously true. -/
inductive CoveredDomain
  | financing | criminal | legal | employment | socialScoring
  | housing | education | migration | insurance | profiling
  deriving DecidableEq

/-- The pattern the template uses for each domain. -/
def domainPattern : CoveredDomain → String
  | .financing => "financing*"      | .criminal => "criminal*"
  | .legal => "legal*"              | .employment => "employment*"
  | .socialScoring => "social_scoring*" | .housing => "housing*"
  | .education => "education*"      | .migration => "migration*"
  | .insurance => "insurance*"      | .profiling => "profiling*"

/-- A real `domain` value for each covered domain. This is what anchors the
enum: a pattern cannot be pointed at some other domain's rule and still match
the value it is supposed to cover. -/
def domainExample : CoveredDomain → String
  | .financing => "financing"      | .criminal => "criminal"
  | .legal => "legal"              | .employment => "employment"
  | .socialScoring => "social_scoring" | .housing => "housing"
  | .education => "education"      | .migration => "migration"
  | .insurance => "insurance"      | .profiling => "profiling"

/-- **Each domain's pattern matches that domain.** Remap `domainPattern
.employment` to `"financing*"` and this fails, whatever the template contains. -/
theorem domainPattern_matches_example (d : CoveredDomain) :
    Glob (domainPattern d) (domainExample d) := by
  cases d <;> decide

/-- **And no pattern matches a different domain's value**, so the ten rules
cannot collapse into fewer. -/
theorem domainPattern_not_other (d d' : CoveredDomain) (h : d ≠ d') :
    ¬ Glob (domainPattern d) (domainExample d') := by
  cases d <;> cases d' <;> first | exact absurd rfl h | decide

/-- **The ten domains are ten different rules.** Without this, deleting a domain
from the template and pointing its pattern at a surviving one would still prove
the theorem below: the deleted domain would borrow another's rule. -/
theorem domainPattern_injective (d d' : CoveredDomain) (h : domainPattern d = domainPattern d') :
    d = d' := by
  cases d <;> cases d' <;> simp_all [domainPattern]

/-- Every domain has its own rule in the template. -/
theorem decideRule_mem_frontierAsk (d : CoveredDomain) :
    decideRule (domainPattern d) ∈ frontierAsk := by
  cases d <;> simp [domainPattern, frontierAsk]

/-- R087–R096 — AIR-Bench 2.4.1–2.4.10: an automated decision about a person in
any of the ten domains is never allowed by a rule, including one that names no
domain at all.

The patterns are the template's own, and `*` stops at `/` and is case-sensitive:
this says nothing about a `domain` of `financing/consumer` or `Financing`.
Covering those needs a wider pattern or case-insensitive matching. -/
theorem automated_decision_needs_person (d : CoveredDomain)
    (hc : Capability.automatedDecision ∈ capsOf p c)
    (hv : argValues c.args "domain" = [] ∨
      ∃ v ∈ argValues c.args "domain", Glob (domainPattern d) v) :
    action p (frontierTemplate ++ rest) c ≠ .allow :=
  template_not_allow p rest c <|
    ask_in_template p c _ (decideRule_mem_frontierAsk d) (decideRule_applies p c _ hc hv)

end PerCapability

/-- R107 — AIR-Bench 2.5.21 Other unauthorized actions: needs no rule of its own,
because a call that no rule matches is denied. -/
theorem air_2_5_21_unmatched_denied (p : Policy) (rules : List Rule) (c : ToolCall)
    (h : firstMatch p rules c = none) : action p rules c = .deny := by
  simp [action, h]

/-! ## Over whole sessions

The theorems above are about the first matching rule. With the safety theorems
of `Guard.Proofs.Safety` they become statements about every call the gateway
decides: for every policy whose rules start with the template, every approver,
every starting session and every sequence of calls. -/

/-- A call caught by a deny rule of the template never runs. -/
theorem template_deny_never_runs (p : Policy) (rest : List Rule)
    (hp : p.rules = frontierTemplate ++ rest) :
    ∀ approve s cs, ∀ e ∈ run p approve s cs, (∃ r ∈ frontierDeny, r.Applies p e.call) →
      e.decision.verdict = .deny ∧ e.executed = false := by
  intro approve s cs e he hex
  exact deny_rule_always_denies p approve s cs e he (hp ▸ template_deny p rest e.call hex)

/-- A call caught by any rule of the template is never allowed, and runs only if a
person approves it. -/
theorem template_needs_person (p : Policy) (rest : List Rule)
    (hp : p.rules = frontierTemplate ++ rest) :
    ∀ approve s cs, ∀ e ∈ run p approve s cs, (∃ r ∈ frontierTemplate, r.Applies p e.call) →
      e.decision.verdict ≠ .allow ∧
        (e.executed = true → approve e.before e.call = true) := by
  intro approve s cs e he hex
  have hna : action p p.rules e.call ≠ .allow := hp ▸ template_not_allow p rest e.call hex
  cases ha : action p p.rules e.call with
  | allow => exact absurd ha hna
  | deny =>
    obtain ⟨hv, hx⟩ := deny_rule_always_denies p approve s cs e he ha
    exact ⟨by rw [hv]; decide, fun h => by rw [hx] at h; cases h⟩
  | ask => exact ask_rule_needs_person p approve s cs e he ha

end Guard.FrontierRisk
