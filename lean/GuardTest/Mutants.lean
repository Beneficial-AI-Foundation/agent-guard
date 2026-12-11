import Guard

/-!
# The specs have teeth

A safety suite can be true, machine-checked and still say nothing. These are the
engines the suite is supposed to reject, each with a proof that it does.

The audit of 2026-12-09 found three engines that the old statements let through.
Each `..._kills_...` below restates the spec with the real `step`/`run` replaced
by the broken one, and proves the result is false.

**What this does and does not catch.** The specs are written against the real
`step` and `run`, so a mutant cannot be substituted into them; each theorem here
carries its own *copy* of the statement, and the copies are detached. So:

* Weaken `classify`, `step` or `run` and the proofs in `Guard.Proofs.Safety`
  fail. That the build does catch.
* Weaken a statement in `Spec/Safety.lean` and **this file stays green** — the
  copies do not refer to it. Not "only if both are weakened together": weakening
  the spec alone is already enough, and a reviewer is the only thing that
  notices.

So these are demonstrations that today's statements have teeth, not regression
tests that keep them. Making them real means parameterising the affected specs
over the engine — a `step`/`run` pair, or a small `Engine` structure —
instantiated with the real one in `Safety.lean` and with each broken one here.
That is tracked in `docs/proofs.md` under Known gaps.
-/

namespace GuardTest.Mutants
open Guard

/-! ## A policy to break things on

Two labels, one connection whose every call is `public` (label `0`), and three
rules: an untrusted read, a high-impact write, and a write that asks. -/

def rRd : Rule :=
  { tool := "s.rd", conds := [], action := .allow, effect := .read,
    untrusted := true, highImpact := false }

def rWr : Rule :=
  { tool := "s.wr", conds := [], action := .allow, effect := .write,
    untrusted := false, highImpact := true }

def rAskWr : Rule :=
  { tool := "s.askwr", conds := [], action := .ask, effect := .write,
    untrusted := false, highImpact := false }

def pKill : Policy :=
  { labelCount := 2
    resources := []
    servers := [{ name := "s", resource := some (.flat 0) }]
    rules := [rRd, rWr, rAskWr] }

def never : Session → ToolCall → Bool := fun _ _ => false

/-! ## M1: the engine reports nothing about any call

`classify` still picks the right rule, but says every call reads label 0, writes
nowhere, is trusted and is low impact. The leak check and the taint check then
never fire, so a session that has read a private repository may publish it.

The old `NoExfiltration`, `ApprovalCannotLeak` and `NoUntrustedSteering` all
held of this engine, because they asked it what it had just said about itself.
Stated against the policy, all three now fail. -/

def classifyM1 (p : Policy) (c : ToolCall) : Class :=
  match firstMatch p p.rules c with
  | some (i, r) =>
    { rule := some (i, r), action := r.action, readLevel := 0, dests := [],
      untrusted := false, highImpact := false }
  | none =>
    { rule := none, action := .deny, readLevel := 0, dests := [],
      untrusted := false, highImpact := false }

def stepM1 (p : Policy) (s : Session) (c : ToolCall) : Decision :=
  let k := classifyM1 p c
  if s.stopped then { verdict := .deny, cause := .stopped, cls := k, next := s }
  else if k.action = .deny then
    { verdict := .deny, cause := if k.rule.isSome then .rule else .noRule, cls := k, next := s }
  else if k.dests.any (· < s.level) then
    { verdict := .deny, cause := .leak, cls := k, next := s }
  else if k.action = .ask then { verdict := .ask, cause := .rule, cls := k, next := s.absorb k }
  else if s.tainted && k.highImpact then
    { verdict := .ask, cause := .untrusted, cls := k, next := s.absorb k }
  else { verdict := .allow, cause := .allowed, cls := k, next := s.absorb k }

def runM1 (p : Policy) (a : Session → ToolCall → Bool) : Session → List ToolCall → List Event
  | _, [] => []
  | s, c :: cs =>
    let d := stepM1 p s c
    let ex := runs d.verdict (a s c)
    let s' := if ex then d.next else s
    { call := c, before := s, decision := d, executed := ex, after := s' } :: runM1 p a s' cs

theorem no_exfiltration_kills_M1 :
    ¬ (∀ p a s cs,
        (∀ e ∈ runM1 p a s cs, e.decision.verdict ≠ .deny →
          ∀ d, WritesAt p e.call d → s.level ≤ d) ∧
        (runM1 p a s cs).Pairwise (fun e₁ e₂ =>
          e₁.executed = true → e₂.decision.verdict ≠ .deny →
            ∀ l d, ReadsAt p e₁.call l → WritesAt p e₂.call d → l ≤ d)) := by
  intro h
  have h1 := (h pKill never { level := 1 } [⟨"s", "wr", []⟩]).1
  have hmem : _ ∈ runM1 pKill never { level := 1 } [⟨"s", "wr", []⟩] := List.mem_cons_self ..
  have hle := h1 _ hmem (by decide) 0 ⟨⟨1, rWr, rfl, rfl⟩, rfl⟩
  cases hle

theorem approval_cannot_leak_kills_M1 :
    ¬ (∀ p a s cs, ∀ e ∈ runM1 p a s cs, e.decision.verdict = .ask →
        ∀ d, WritesAt p e.call d → e.before.level ≤ d) := by
  intro h
  have h1 := h pKill never { level := 1 } [⟨"s", "askwr", []⟩]
  have hmem : _ ∈ runM1 pKill never { level := 1 } [⟨"s", "askwr", []⟩] := List.mem_cons_self ..
  have hle := h1 _ hmem (by decide) 0 ⟨⟨2, rAskWr, rfl, rfl⟩, rfl⟩
  cases hle

theorem no_untrusted_steering_kills_M1 :
    ¬ (∀ p a s cs,
        (s.tainted = true → ∀ e ∈ runM1 p a s cs,
          HighImpact p e.call → e.decision.verdict ≠ .allow) ∧
        (runM1 p a s cs).Pairwise (fun e₁ e₂ =>
          e₁.executed = true → Outsider p e₁.call →
            HighImpact p e₂.call → e₂.decision.verdict ≠ .allow)) := by
  intro h
  have h1 := (h pKill never { tainted := true } [⟨"s", "wr", []⟩]).1 rfl
  have hmem : _ ∈ runM1 pKill never { tainted := true } [⟨"s", "wr", []⟩] := List.mem_cons_self ..
  exact h1 _ hmem ⟨1, rWr, rfl, rfl⟩ (by decide)

/-! ## M2: the engine denies everything

Safe, useless, and it satisfied every trace spec in the suite until
`SafeAllowAllowed` was added. -/

def stepM2 (p : Policy) (s : Session) (c : ToolCall) : Decision :=
  { verdict := .deny, cause := .noRule, cls := classify p c, next := s }

theorem safe_allow_allowed_kills_M2 :
    ¬ (∀ p s c, s.stopped = false →
        ∀ i r, firstMatch p p.rules c = some (i, r) → r.action = .allow →
          (r.effect.writes = true → s.level ≤ writeLabel p c) →
          (s.tainted = true → r.highImpact = false) →
          (stepM2 p s c).verdict = .allow ∧ (stepM2 p s c).cause = .allowed) := by
  intro h
  have h1 := h pKill {} ⟨"s", "rd", []⟩ rfl 0 rRd rfl rfl
    (fun hc => by cases hc) (fun ht => by cases ht)
  cases h1.1

/-! ## M6: `step` clears the stopped flag

Invisible inside a run — a stopped session executes nothing and keeps its old
state either way — which is why the old `StoppedSticky`, stated only about runs,
held of it. The statement now reaches `step` itself. -/

def stepM6 (p : Policy) (s : Session) (c : ToolCall) : Decision :=
  let d := step p s c
  if s.stopped then { d with next := { s with stopped := false } } else d

theorem stopped_sticky_kills_M6 :
    ¬ ((∀ p s c, (stepM6 p s c).next.stopped = s.stopped) ∧
       (∀ (s : Session) (k : Class), (s.absorb k).stopped = s.stopped) ∧
       (∀ p approve s cs, s.stopped = true →
         ∀ e ∈ run p approve s cs,
           e.before.stopped = true ∧ e.decision.next.stopped = true
             ∧ e.after.stopped = true)) := by
  intro h
  have h1 := h.1 pKill { stopped := true } ⟨"s", "rd", []⟩
  simp [stepM6] at h1

/-! ## M3: the ten automated-decision rules are deleted

`automated_decision_needs_person` used to take "this domain's rule is in the
template" as a hypothesis, so a template with no domain rules at all satisfied
it: there was no such rule, so there was nothing to prove. Naming the ten
domains in `CoveredDomain` is what turns the hypothesis into an obligation. -/

open Guard.FrontierRisk in
def frontierTemplateM3 : List Rule := frontierDeny ++ [askCap .sendMessage]

open Guard.FrontierRisk in
theorem automated_decision_needs_person_kills_M3 :
    ¬ (∀ (p : Policy) (rest : List Rule) (c : ToolCall) (d : CoveredDomain),
        Capability.automatedDecision ∈ capsOf p c →
        (argValues c.args "domain" = [] ∨
          ∃ v ∈ argValues c.args "domain", Glob (domainPattern d) v) →
        action p (frontierTemplateM3 ++ rest) c ≠ .allow) := by
  intro h
  let p : Policy :=
    { labelCount := 1, resources := [], rules := []
      servers := [{ name := "hr", caps := [⟨.automatedDecision, ["decide"]⟩] }] }
  let allowAll : Rule :=
    { tool := "**", conds := [], action := .allow, effect := .read,
      untrusted := false, highImpact := false }
  exact h p [allowAll] ⟨"hr", "decide", [("domain", .str "financing")]⟩ .financing
    (by decide) (Or.inr ⟨"financing", by decide, by decide⟩) (by decide)

/-! ## M7: every `ask` is quietly turned into a `deny`

Safe, and nobody is ever asked. Every other statement held of it: `ask` rules
only ever said what must *not* happen. -/

def stepAskDeny (p : Policy) (s : Session) (c : ToolCall) : Decision :=
  let d := step p s c
  if d.verdict = .ask then { d with verdict := .deny, cause := .rule } else d

theorem safe_ask_asked_kills_M7 :
    ¬ (∀ p s c, s.stopped = false →
        ∀ i r, firstMatch p p.rules c = some (i, r) → r.action = .ask →
          (r.effect.writes = true → s.level ≤ writeLabel p c) →
          (stepAskDeny p s c).verdict = .ask ∧ (stepAskDeny p s c).cause = .rule) := by
  intro h
  have h1 := h pKill {} ⟨"s", "askwr", []⟩ rfl 2 rAskWr rfl rfl (fun _ => Nat.zero_le _)
  cases h1.1

/-! ## M8: `step` stops every session

The mirror of M6. `s.stopped = true → next.stopped = true` is satisfied by an
engine that sets the flag rather than one that keeps it, which would stop every
session after its first call. The statement is an equality for this reason. -/

def stepStopAll (p : Policy) (s : Session) (c : ToolCall) : Decision :=
  let d := step p s c
  { d with next := { d.next with stopped := true } }

theorem stopped_sticky_kills_M8 :
    ¬ ((∀ p s c, (stepStopAll p s c).next.stopped = s.stopped) ∧
       (∀ (s : Session) (k : Class), (s.absorb k).stopped = s.stopped) ∧
       (∀ p approve s cs, s.stopped = true →
         ∀ e ∈ run p approve s cs,
           e.before.stopped = true ∧ e.decision.next.stopped = true
             ∧ e.after.stopped = true)) := by
  intro h
  have h1 := h.1 pKill {} ⟨"s", "rd", []⟩
  simp [stepStopAll] at h1

/-! ## M9: nothing is ever absorbed

The session never moves, so no read is ever remembered and nothing is ever a
leak. `LevelMonotone` holds (the level never falls), and `NoExfiltration` holds
(the level is always 0, so every write is at or above it). -/

def stepNoAbsorb (p : Policy) (s : Session) (c : ToolCall) : Decision :=
  { step p s c with next := s }

theorem absorbs_what_it_reads_kills_M9 :
    ¬ (∀ p s c, (stepNoAbsorb p s c).verdict ≠ .deny →
        ∀ i r, firstMatch p p.rules c = some (i, r) →
          (stepNoAbsorb p s c).next.level
              = max s.level (if r.effect.reads then readLabel p c else 0) ∧
          (stepNoAbsorb p s c).next.tainted = (s.tainted || r.untrusted)) := by
  intro h
  have h1 := h pKill {} ⟨"s", "rd", []⟩ (by decide) 0 rRd rfl
  cases h1.2

/-! ## M10: the run decides nothing at all

Every trace property is "for every event of the run", so a `run` that returns no
events satisfies all of them without deciding a single call. Eleven of the
statements went vacuous together, and nothing in the suite noticed until
`RunMatchesStep` required the calls back. -/

def runEmpty (_ : Policy) (_ : Session → ToolCall → Bool) :
    Session → List ToolCall → List Event
  | _, _ => []

theorem run_matches_step_kills_M10 :
    ¬ (∀ p a s cs, (runEmpty p a s cs).map Event.call = cs) := by
  intro h
  have h1 := h pKill never {} [⟨"s", "rd", []⟩]
  simp [runEmpty] at h1

end GuardTest.Mutants
