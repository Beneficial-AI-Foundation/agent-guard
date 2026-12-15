import Challenge.Definitions.Guard.Spec.Session
import Guard.Impl.Glob

/-!
# Safety theorems (statements only)

Each property below is a `Prop`; `Guard.Proofs.Safety` proves every one of them.
They are stated for **every** policy `p`, **every** approver `approve` (the
person answering `ask`, who may say yes to anything), **every** starting session
`s` and **every** sequence of calls `cs`, so they hold however the agent is
tricked into choosing its calls.

`run p approve s cs` is the list of decided calls; `e.executed` says whether a
call actually ran. `List.Pairwise R l` means `R e₁ e₂` for every `e₁` that comes
**before** `e₂` in `l`.
-/

namespace Guard

/-! ## What a call reads and writes

The specs below talk about the label a call reads, the label it writes to,
whether it may bring back outsider text, and whether it is high impact. Those
are facts about the **policy**: the first rule that matches the call, that
rule's `effect`, `source` and `impact`, and the label the `resources` give the
thing the call names.

They deliberately do not read `Decision.cls`, the summary `step` attaches to its
own answer. A spec written against `cls` lets the decision engine mark its own
work: a `classify` reporting no destinations, read level 0 and nothing untrusted
for every call would satisfy it while allowing a private read and a public write
in the same session. Stating the properties against `firstMatch` and the labels
makes the engine answer to the rule file instead. -/

/-- The rule that decides `c` — the first one that matches — says `P`. -/
def HasRule (p : Policy) (c : ToolCall) (P : Rule → Prop) : Prop :=
  ∃ i r, firstMatch p p.rules c = some (i, r) ∧ P r

/-- `c` reads, and `l` is the label of what it reads. -/
def ReadsAt (p : Policy) (c : ToolCall) (l : Label) : Prop :=
  HasRule p c (fun r => r.effect.reads = true) ∧ l = readLabel p c

/-- `c` writes, and `l` is the label of the place it writes to. -/
def WritesAt (p : Policy) (c : ToolCall) (l : Label) : Prop :=
  HasRule p c (fun r => r.effect.writes = true) ∧ l = writeLabel p c

/-- `c` may bring back text from outsiders (`source: untrusted`). -/
def Outsider (p : Policy) (c : ToolCall) : Prop :=
  HasRule p c (fun r => r.untrusted = true)

/-- `c` is high impact (`impact: high`). -/
def HighImpact (p : Policy) (c : ToolCall) : Prop :=
  HasRule p c (fun r => r.highImpact = true)

/-! ## The decision -/

/-- **The matcher that runs equals the spec.** It is the one part of the
decision with an implementation of its own; everything else in the typed core
runs the spec's definitions directly. `Wire/` and the Python gateway are
trusted, not proved. -/
def ImplEqSpec : Prop :=
  ∀ pat s : String, Impl.glob pat s = true ↔ Glob pat s

/-- **A run is the calls, decided one at a time, in order.** Every call gets
exactly one event and they come in the order the agent made them; each event's
decision is `step` applied to the session that event started in; and the run
starts at `s` and carries on from where each event left the session.

Everything else about a run is stated as "for every event of the run", which an
engine that returned *no* events would satisfy without deciding anything. Eleven
of the theorems on this page go vacuous together without this one. -/
def RunMatchesStep : Prop :=
  ∀ p approve s cs,
    (run p approve s cs).map Event.call = cs ∧
    (∀ e ∈ run p approve s cs,
      e.decision = step p e.before e.call ∧
      e.executed = runs e.decision.verdict (approve e.before e.call) ∧
      e.after = (if e.executed then e.decision.next else e.before)) ∧
    (∀ e es, run p approve s cs = e :: es →
      e.before = s ∧ es = run p approve e.after cs.tail)

/-- **A call is executed if and only if it was allowed, or asked and approved.**
This is the `enforce`-mode run model; forwarding itself is the gateway's job. -/
def ExecutedOnlyIfAllowed : Prop :=
  ∀ p approve s cs, ∀ e ∈ run p approve s cs,
    e.executed = true ↔
      (e.decision.verdict = .allow ∨
        (e.decision.verdict = .ask ∧ approve e.before e.call = true))

/-- **A call matching no rule is denied and never executed.** -/
def UnmatchedDenied : Prop :=
  ∀ p approve s cs, ∀ e ∈ run p approve s cs,
    firstMatch p p.rules e.call = none →
      e.decision.verdict = .deny ∧ e.executed = false

/-- **If the first matching rule says deny, the call never runs.** -/
def DenyRuleAlwaysDenies : Prop :=
  ∀ p approve s cs, ∀ e ∈ run p approve s cs,
    action p p.rules e.call = .deny →
      e.decision.verdict = .deny ∧ e.executed = false

/-- **If the first matching rule says ask, the call never runs without a person.** -/
def AskRuleNeedsPerson : Prop :=
  ∀ p approve s cs, ∀ e ∈ run p approve s cs,
    action p p.rules e.call = .ask →
      e.decision.verdict ≠ .allow ∧
        (e.executed = true → approve e.before e.call = true)

/-- **Only an allow rule can allow.** -/
def AllowNeedsAllowRule : Prop :=
  ∀ p approve s cs, ∀ e ∈ run p approve s cs,
    e.decision.verdict = .allow → action p p.rules e.call = .allow

/-- **An allow rule really does allow.** The converse of `AllowNeedsAllowRule`,
and the only property here that an engine denying every call would fail: a call
whose first matching rule says allow is allowed, in a session that has not been
stopped, as long as it does not write below the session's level and is not high
impact in a session that has read outsider text. Those two conditions are the
only reasons the rest of this file gives for overriding an allow rule.

Without it, everything else on this page is satisfied by `deny` on everything,
which is safe and useless. -/
def SafeAllowAllowed : Prop :=
  ∀ (p : Policy) (s : Session) (c : ToolCall), s.stopped = false →
    ∀ i r, firstMatch p p.rules c = some (i, r) → r.action = .allow →
      (r.effect.writes = true → s.level ≤ writeLabel p c) →
      (s.tainted = true → r.highImpact = false) →
      (step p s c).verdict = .allow ∧ (step p s c).cause = .allowed

/-- **An ask rule really does ask.** The same for `ask`: a person is shown the
call rather than the call being quietly denied. Without this, an engine that
turned every `ask` into a `deny` would satisfy everything else here — nothing
unsafe, and nobody ever asked.

Both routes to a person: the rule saying `ask`, and a high-impact call in a
session that has read outsider text. -/
def SafeAskAsked : Prop :=
  (∀ (p : Policy) (s : Session) (c : ToolCall), s.stopped = false →
    ∀ i r, firstMatch p p.rules c = some (i, r) → r.action = .ask →
      (r.effect.writes = true → s.level ≤ writeLabel p c) →
      (step p s c).verdict = .ask ∧ (step p s c).cause = .rule) ∧
  (∀ (p : Policy) (s : Session) (c : ToolCall), s.stopped = false → s.tainted = true →
    ∀ i r, firstMatch p p.rules c = some (i, r) → r.action = .allow → r.highImpact = true →
      (r.effect.writes = true → s.level ≤ writeLabel p c) →
      (step p s c).verdict = .ask ∧ (step p s c).cause = .untrusted)

/-- **A call that is not denied is absorbed, exactly.** What one step does to the
session: the level rises to cover what the deciding rule says the call reads, and
the outsider mark is set if that rule says it may bring back outsider text.
Neither more nor less.

`LevelMonotone` says the level never falls and `NoExfiltration` says where a
call may write; this is what pins the number in between to the rule file.
Without it an engine could absorb nothing and still satisfy both. -/
def AbsorbsWhatItReads : Prop :=
  ∀ (p : Policy) (s : Session) (c : ToolCall), (step p s c).verdict ≠ .deny →
    ∀ i r, firstMatch p p.rules c = some (i, r) →
      (step p s c).next.level = max s.level (if r.effect.reads then readLabel p c else 0) ∧
      (step p s c).next.tainted = (s.tainted || r.untrusted)

/-- **No exfiltration.** Nothing goes to a place below what was already read:
every call that isn't denied (so every call that runs, and every call shown to a
person) writes only to labels at least the starting level, and at least the
label of everything read by an earlier call that ran. -/
def NoExfiltration : Prop :=
  ∀ p approve s cs,
    (∀ e ∈ run p approve s cs, e.decision.verdict ≠ .deny →
      ∀ d, WritesAt p e.call d → s.level ≤ d) ∧
    (run p approve s cs).Pairwise (fun e₁ e₂ =>
      e₁.executed = true → e₂.decision.verdict ≠ .deny →
        ∀ l d, ReadsAt p e₁.call l → WritesAt p e₂.call d → l ≤ d)

/-- **The session level never goes down**, within a call or from one call to the next. -/
def LevelMonotone : Prop :=
  ∀ p approve s cs,
    (∀ e ∈ run p approve s cs, e.before.level ≤ e.after.level) ∧
    (run p approve s cs).Pairwise (fun e₁ e₂ => e₁.after.level ≤ e₂.before.level)

/-- **No untrusted steering.** After outsider text has been read (before the
session started, or by an earlier call that ran), no high-impact call is allowed
without a person. -/
def NoUntrustedSteering : Prop :=
  ∀ p approve s cs,
    (s.tainted = true → ∀ e ∈ run p approve s cs,
      HighImpact p e.call → e.decision.verdict ≠ .allow) ∧
    (run p approve s cs).Pairwise (fun e₁ e₂ =>
      e₁.executed = true → Outsider p e₁.call →
        HighImpact p e₂.call → e₂.decision.verdict ≠ .allow)

/-- **The kill switch.** Once a person has stopped the session, nothing runs:
no call in the rest of the run is executed, whatever the rules say and whoever
answers `ask`. -/
def KillSwitch : Prop :=
  ∀ p approve s cs, s.stopped = true →
    ∀ e ∈ run p approve s cs, e.executed = false

/-- **Only a person moves the stopped flag.** The companion to `KillSwitch`:
neither `step` nor absorbing what a call read changes it in either direction, so
the property above cannot be escaped part-way through a run.

An equality, not "stopped stays stopped". The weaker form is satisfied by an
engine that sets the flag on every call, which would stop every session after
its first — safe, and not what anyone asked for. And it is said of `step` and
`absorb` rather than only of the run, because a stopped session executes nothing
and keeps its old state, so the run alone says nothing about `step`. -/
def StoppedSticky : Prop :=
  (∀ (p : Policy) (s : Session) (c : ToolCall), (step p s c).next.stopped = s.stopped) ∧
  (∀ (s : Session) (k : Class), (s.absorb k).stopped = s.stopped) ∧
  (∀ p approve s cs, s.stopped = true →
    ∀ e ∈ run p approve s cs,
      e.before.stopped = true ∧ e.decision.next.stopped = true ∧ e.after.stopped = true)
/-! ## Resources

`NoExfiltration` is about the labels a call reads and writes; `resources` is
what decides those labels. These three say the slot behaves. -/

/-- **A server the policy does not list names no resource.** Nothing is assumed
about a connection that hasn't been declared, so its calls take the safe labels
below rather than a guess at how it names things. -/
def UnlistedServerNamesNothing : Prop :=
  ∀ p c, serverOf p c = none → knownLabel p c = none

/-- **A flat server has exactly its declared label**, whatever the call's
arguments are: nothing it reads pushes a session at or below `l` above `l`, and
a session that has read above `l` cannot write to it. This is what stops a
second connection from poisoning the session on its first read.

The last two parts are about `step`, so the sentence above is a claim about
decisions rather than about two helper functions. -/
def FlatServerLabel : Prop :=
  ∀ (p : Policy) (c : ToolCall) (l : Label), serverResource p c = some (.flat l) →
    readLabel p c = l ∧ writeLabel p c = l ∧
    (∀ s, s.level ≤ l → (step p s c).next.level ≤ l ∧ (step p s c).cause ≠ .leak) ∧
    (∀ s, l < s.level → HasRule p c (fun r => r.effect.writes = true) →
      (step p s c).verdict = .deny)

/-- **A named resource takes the label the rule file gives it.** For a connection
that names what a call touches by its arguments (GitHub's `owner/repo`): the
first `resources` entry whose pattern matches that name fixes both labels, and a
name no entry matches is unnameable, handled below.

`ReadsAt` and `WritesAt` defer to `readLabel` and `writeLabel`, so those have to
be pinned to the rule file or the data-flow theorems say only that the engine
agrees with itself. `FlatServerLabel` does it for a flat connection and
`UnknownResourceIsSafe` for an unnameable one; this is the third case, and the
one the GitHub profile actually uses. -/
def KeyedResourceLabel : Prop :=
  ∀ (p : Policy) (c : ToolCall) (names : List String) (name : String),
    serverResource p c = some (.keys names) → resourceName names c.args = some name →
    (∀ pre rl post, p.resources = pre ++ rl :: post →
      (∀ r ∈ pre, ¬ Glob (lower r.pat) name) → Glob (lower rl.pat) name →
        readLabel p c = rl.label ∧ writeLabel p c = rl.label ∧
        (∀ s, rl.label < s.level → HasRule p c (fun r => r.effect.writes = true) →
          (step p s c).verdict = .deny) ∧
        (∀ s, HasRule p c (fun r => r.effect.reads = true) → (step p s c).verdict ≠ .deny →
          rl.label ≤ (step p s c).next.level)) ∧
    ((∀ rl ∈ p.resources, ¬ Glob (lower rl.pat) name) →
      readLabel p c = p.top ∧ writeLabel p c = 0)

/-- **An unnameable resource still counts in the safe direction.** Reading it
is treated as the highest label and writing to it as the lowest — no call reads
higher and none writes lower — so a server the policy says nothing about can
never be used to launder data: a session that has read anything cannot write to
it, and reading it takes the session to the top.

Needs `PolicyWF`. With no labels at all, or a label out of range, "the highest
label" is not the highest, and an unknown resource would read *below* a
declared secret. `Guard.Wire.Validate` rejects such a policy. -/
def UnknownResourceIsSafe : Prop :=
  ∀ p, PolicyWF p → ∀ c, knownLabel p c = none →
    readLabel p c = p.top ∧ writeLabel p c = 0 ∧
    (∀ c', readLabel p c' ≤ readLabel p c) ∧
    (∀ c', writeLabel p c ≤ writeLabel p c') ∧
    (∀ s, 0 < s.level → HasRule p c (fun r => r.effect.writes = true) →
      (step p s c).verdict = .deny) ∧
    (∀ s, HasRule p c (fun r => r.effect.reads = true) → (step p s c).verdict ≠ .deny →
      p.top ≤ (step p s c).next.level)

/-! ## Capabilities

A rule may select on a **capability** rather than a tool name. These say the
selection is scoped: a capability rule reaches only the tools a connection
declared for it, and a rule that names no capability behaves as it does today. -/

/-- **A capability rule needs a declaration.** It never applies to a call whose
server did not declare that capability for that tool — so pasting
`capability: send_message, action: ask` at the top of a rule file cannot reach
a server that never said it sends anything. -/
def CapabilityNeedsDeclaration : Prop :=
  ∀ (p : Policy) (r : Rule) (c : ToolCall) (cp : Capability),
    r.cap = some cp → cp ∉ capsOf p c → ¬ r.Applies p c

/-- **An unlisted server has no capabilities**, so no capability rule fires for
it and its calls fall through to the rules selected by name — and, failing
those, to deny. -/
def UnlistedServerHasNoCaps : Prop :=
  ∀ p c, serverOf p c = none → capsOf p c = []

/-- **Rules selected by name are unchanged.** A rule with no `capability` applies
exactly when its tool pattern and conditions say so, as every rule does today. -/
def NameRulesUnchanged : Prop :=
  ∀ (p : Policy) (r : Rule) (c : ToolCall), r.cap = none →
    (r.Applies p c ↔ Glob r.tool c.name ∧ ∀ cd ∈ r.conds, cd.Holds r.action c.args)

/-- **A call sent to a person is already within the leak rules**, so approving it
can't leak data. -/
def ApprovalCannotLeak : Prop :=
  ∀ p approve s cs, ∀ e ∈ run p approve s cs,
    e.decision.verdict = .ask →
      ∀ d, WritesAt p e.call d → e.before.level ≤ d

end Guard
