import Guard.Spec.Safety
import Guard.Proofs.Glob

/-!
# Proofs of the safety theorems

Every property stated in `Guard.Spec.Safety` is proved here. The proofs go in
three layers:

1. facts about a single `step` (what each verdict implies);
2. facts about every event of a `run` (it was decided by `step`, and the session
   only ever grows);
3. the theorems themselves, which combine the two.
-/

namespace Guard

variable {p : Policy} {s : Session} {c : ToolCall}

/-! ## 1. One step -/

theorem classify_action (p : Policy) (c : ToolCall) :
    (classify p c).action = action p p.rules c := by
  unfold classify action
  split <;> simp_all

theorem classify_none (h : firstMatch p p.rules c = none) : (classify p c).action = .deny := by
  simp [classify_action, action, h]

/-- Everything the safety proofs need to know about one `step`. -/
theorem step_facts (p : Policy) (s : Session) (c : ToolCall) :
    (step p s c).cls = classify p c ∧
    ((classify p c).action = .deny → (step p s c).verdict = .deny) ∧
    ((step p s c).verdict ≠ .deny →
      (∀ d ∈ (classify p c).dests, s.level ≤ d) ∧
      (step p s c).next = s.absorb (classify p c)) ∧
    ((step p s c).verdict = .allow →
      (classify p c).action = .allow ∧ (s.tainted = true → (classify p c).highImpact = false)) := by
  simp only [step]
  repeat' split
  all_goals
    simp only [List.any_eq_true, decide_eq_true_eq, not_exists, not_and, Nat.not_lt,
      Bool.and_eq_true] at *
    refine ⟨?_, ?_, ?_, ?_⟩ <;> (try intros) <;> simp_all
  all_goals
    rename_i h _
    cases hk : (classify p c).action <;> simp_all

theorem step_cls : (step p s c).cls = classify p c := (step_facts p s c).1

theorem step_deny_of_action (h : (classify p c).action = .deny) :
    (step p s c).verdict = .deny := (step_facts p s c).2.1 h

theorem step_dests (h : (step p s c).verdict ≠ .deny) :
    ∀ d ∈ (classify p c).dests, s.level ≤ d := ((step_facts p s c).2.2.1 h).1

theorem step_next (h : (step p s c).verdict ≠ .deny) :
    (step p s c).next = s.absorb (classify p c) := ((step_facts p s c).2.2.1 h).2

theorem step_allow (h : (step p s c).verdict = .allow) :
    (classify p c).action = .allow ∧ (s.tainted = true → (classify p c).highImpact = false) :=
  (step_facts p s c).2.2.2 h

theorem step_ask_not_allow (h : (classify p c).action = .ask) : (step p s c).verdict ≠ .allow := by
  intro ha
  have := (step_allow ha).1
  simp_all

theorem runs_not_deny {v : Verdict} {b : Bool} (h : runs v b = true) : v ≠ .deny := by
  cases v <;> simp_all [runs]

/-- A stopped session denies before it looks at anything else. -/
theorem step_stopped (h : s.stopped = true) : (step p s c).verdict = .deny := by
  simp [step, h]

/-- So nothing runs, and the session is left exactly as it was. -/
theorem stopped_not_executed (p : Policy) (s : Session) (c : ToolCall) (b : Bool)
    (h : s.stopped = true) : runs (step p s c).verdict b = false := by
  rw [step_stopped h]; rfl

/-- After a call: the session never shrinks, and if the call ran it absorbed what was read. -/
theorem after_facts (p : Policy) (s : Session) (c : ToolCall) (b : Bool) :
    let s' := if runs (step p s c).verdict b then (step p s c).next else s
    s.level ≤ s'.level ∧ (s.tainted = true → s'.tainted = true) ∧
    (runs (step p s c).verdict b = true →
      (classify p c).readLevel ≤ s'.level ∧
      ((classify p c).untrusted = true → s'.tainted = true)) := by
  intro s'
  by_cases hr : runs (step p s c).verdict b = true
  · have hn := step_next (runs_not_deny hr)
    simp only [s', hr, ite_true, hn, Session.absorb]
    refine ⟨Nat.le_max_left _ _, fun ht => by simp [ht], fun _ => ⟨Nat.le_max_right _ _, ?_⟩⟩
    intro hu; simp [hu]
  · simp only [s', hr, ite_false, Bool.false_eq_true]
    exact ⟨Nat.le_refl _, id, fun h => h.elim⟩

/-! ## 2. Every event of a run -/

theorem run_cons (p : Policy) (a : Session → ToolCall → Bool) (s : Session) (c : ToolCall)
    (cs : List ToolCall) :
    run p a s (c :: cs) =
      { call := c, before := s, decision := step p s c,
        executed := runs (step p s c).verdict (a s c),
        after := if runs (step p s c).verdict (a s c) then (step p s c).next else s } ::
      run p a (if runs (step p s c).verdict (a s c) then (step p s c).next else s) cs := rfl

/-- Every event was decided by `step` from the session before it, ran exactly when
`runs` says so, and started from a session at least as high as the run's start. -/
theorem run_facts (p : Policy) (a : Session → ToolCall → Bool) :
    ∀ (cs : List ToolCall) (s : Session), ∀ e ∈ run p a s cs,
      e.decision = step p e.before e.call ∧
      e.executed = runs e.decision.verdict (a e.before e.call) ∧
      e.after = (if e.executed then e.decision.next else e.before) ∧
      s.level ≤ e.before.level ∧ (s.tainted = true → e.before.tainted = true)
  | [], _, e, he => by simp [run] at he
  | c :: cs, s, e, he => by
    rw [run_cons, List.mem_cons] at he
    rcases he with rfl | he
    · exact ⟨rfl, rfl, rfl, Nat.le_refl _, id⟩
    · obtain ⟨h1, h2, h3, h4, h5⟩ := run_facts p a cs _ e he
      obtain ⟨g1, g2, -⟩ := after_facts p s c (a s c)
      exact ⟨h1, h2, h3, Nat.le_trans g1 h4, fun ht => h5 (g2 ht)⟩

/-- **The bridge from `cls` to the policy.** What `step` recorded about a call
equals what the rule deciding that call says. The specs are stated against the
policy; the proofs below go through `cls`, and this is what connects them. -/
private theorem event_class {p : Policy} {a : Session → ToolCall → Bool} {s : Session}
    {cs : List ToolCall} {e : Event} (he : e ∈ run p a s cs) {i : Nat} {r : Rule}
    (hm : firstMatch p p.rules e.call = some (i, r)) :
    e.decision.cls.readLevel = (if r.effect.reads then readLabel p e.call else 0) ∧
    e.decision.cls.dests = (if r.effect.writes then [writeLabel p e.call] else []) ∧
    e.decision.cls.untrusted = r.untrusted ∧
    e.decision.cls.highImpact = r.highImpact := by
  rw [(run_facts p a cs s e he).1, step_cls]
  simp [classify, hm]

/-! ## 3. The theorems -/

theorem impl_eq_spec : ImplEqSpec := glob_correct

theorem run_matches_step : RunMatchesStep := by
  intro p a s cs
  refine ⟨?_, fun e he => (run_facts p a cs s e he).1 ▸ ⟨rfl, ?_, ?_⟩, ?_⟩
  · induction cs generalizing s with
    | nil => rfl
    | cons c cs ih => rw [run_cons]; simpa using ih _
  · exact (run_facts p a cs s e he).2.1
  · exact (run_facts p a cs s e he).2.2.1
  · cases cs with
    | nil => intro e es h; simp [run] at h
    | cons c cs =>
      intro e es h
      rw [run_cons] at h
      cases h
      exact ⟨rfl, rfl⟩

theorem executed_only_if_allowed : ExecutedOnlyIfAllowed := by
  intro p a s cs e he
  obtain ⟨-, hx, -⟩ := run_facts p a cs s e he
  rw [hx]
  cases e.decision.verdict <;> simp [runs]

theorem unmatched_denied : UnmatchedDenied := by
  intro p a s cs e he hm
  obtain ⟨hd, hx, -⟩ := run_facts p a cs s e he
  have hv : e.decision.verdict = .deny := by rw [hd]; exact step_deny_of_action (classify_none hm)
  exact ⟨hv, by rw [hx, hv]; rfl⟩

theorem deny_rule_always_denies : DenyRuleAlwaysDenies := by
  intro p a s cs e he hm
  obtain ⟨hd, hx, -⟩ := run_facts p a cs s e he
  have hv : e.decision.verdict = .deny := by
    rw [hd]; exact step_deny_of_action (by rw [classify_action]; exact hm)
  exact ⟨hv, by rw [hx, hv]; rfl⟩

theorem ask_rule_needs_person : AskRuleNeedsPerson := by
  intro p a s cs e he hm
  obtain ⟨hd, hx, -⟩ := run_facts p a cs s e he
  have hna : e.decision.verdict ≠ .allow := by
    rw [hd]; exact step_ask_not_allow (by rw [classify_action]; exact hm)
  refine ⟨hna, fun hex => ?_⟩
  rw [hx] at hex
  cases hv : e.decision.verdict <;> simp_all [runs]

theorem allow_needs_allow_rule : AllowNeedsAllowRule := by
  intro p a s cs e he hv
  obtain ⟨hd, -⟩ := run_facts p a cs s e he
  rw [hd] at hv
  rw [← classify_action]
  exact (step_allow hv).1

theorem safe_allow_allowed : SafeAllowAllowed := by
  intro p s c hs i r hm ha hwr hhi
  have hdest : ((if r.effect.writes = true then [writeLabel p c] else []).any
      (fun x => decide (x < s.level))) = false := by
    cases h : r.effect.writes
    · rfl
    · simp [Nat.not_lt_of_ge (hwr h)]
  have htaint : (s.tainted && r.highImpact) = false := by
    cases ht : s.tainted
    · rfl
    · simp [hhi ht]
  simp [step, hs, classify, hm, ha, hdest, htaint]

theorem safe_ask_asked : SafeAskAsked := by
  have hd : ∀ (p : Policy) (s : Session) (c : ToolCall) (r : Rule),
      (r.effect.writes = true → s.level ≤ writeLabel p c) →
      ((if r.effect.writes = true then [writeLabel p c] else []).any
        (fun x => decide (x < s.level))) = false := by
    intro p s c r hwr
    cases h : r.effect.writes
    · rfl
    · simp [Nat.not_lt_of_ge (hwr h)]
  constructor
  · intro p s c hs i r hm ha hwr
    simp [step, hs, classify, hm, ha, hd p s c r hwr]
  · intro p s c hs ht i r hm ha hh hwr
    simp [step, hs, ht, classify, hm, ha, hh, hd p s c r hwr]

theorem absorbs_what_it_reads : AbsorbsWhatItReads := by
  intro p s c hnd i r hm
  rw [step_next hnd]
  simp [Session.absorb, classify, hm]

/-! ### The kill switch -/

theorem kill_switch : KillSwitch := by
  intro p a s cs
  induction cs generalizing s with
  | nil => intro _ e he; simp [run] at he
  | cons c cs ih =>
    intro hs e he
    have hx := stopped_not_executed p s c (a s c) hs
    rw [run_cons, List.mem_cons] at he
    rcases he with rfl | he
    · exact hx
    · rw [hx] at he
      simp only [Bool.false_eq_true, ite_false] at he
      exact ih s hs e he

/-- The run half of `StoppedSticky`: within a run from a stopped session, every
event starts and ends stopped. -/
private theorem stopped_sticky_run :
    ∀ (p : Policy) (a : Session → ToolCall → Bool) (s : Session) (cs : List ToolCall),
      s.stopped = true →
      ∀ e ∈ run p a s cs, e.before.stopped = true ∧ e.after.stopped = true := by
  intro p a s cs
  induction cs generalizing s with
  | nil => intro _ e he; simp [run] at he
  | cons c cs ih =>
    intro hs e he
    have hx := stopped_not_executed p s c (a s c) hs
    rw [run_cons, List.mem_cons] at he
    rcases he with rfl | he
    · exact ⟨hs, by simp only [hx, Bool.false_eq_true, ite_false]; exact hs⟩
    · rw [hx] at he
      simp only [Bool.false_eq_true, ite_false] at he
      exact ih s hs e he

theorem stopped_sticky : StoppedSticky := by
  refine ⟨fun p s c => ?_, fun _ _ => rfl, ?_⟩
  · show (step p s c).next.stopped = s.stopped
    simp only [step]
    repeat (first | rfl | split)
  · intro p a s cs hs e he
    obtain ⟨hb, ha⟩ := stopped_sticky_run p a s cs hs e he
    have hd := (run_facts p a cs s e he).1
    have hnext : e.decision.next.stopped = true := by rw [hd]; simp [step, hb]
    exact ⟨hb, hnext, ha⟩

/-! ### Capabilities -/

theorem capability_needs_declaration : CapabilityNeedsDeclaration := by
  intro p r c cp hcap hnot ha
  exact hnot (by simpa [Rule.CapHolds, hcap] using ha.2.1)

theorem unlisted_server_has_no_caps : UnlistedServerHasNoCaps := by
  intro p c h
  simp [capsOf, h]

theorem name_rules_unchanged : NameRulesUnchanged := by
  intro p r c h
  simp [Rule.Applies, Rule.CapHolds, h]

/-! ### Resources -/

theorem unlisted_server_names_nothing : UnlistedServerNamesNothing := by
  intro p c h
  simp [knownLabel, serverResource, h]

private theorem flat_server_label_labels (p : Policy) (c : ToolCall) (l : Label)
    (h : serverResource p c = some (.flat l)) :
    readLabel p c = l ∧ writeLabel p c = l := by
  simp [readLabel, writeLabel, knownLabel, h]

theorem flat_server_label : FlatServerLabel := by
  intro p c l hl
  obtain ⟨hr, hw⟩ := flat_server_label_labels p c l hl
  refine ⟨hr, hw, ?_, ?_⟩
  · intro s hle
    by_cases hs : s.stopped = true
    · simp [step, hs, hle]
    · cases hfm : firstMatch p p.rules c with
      | none =>
        simp [step, classify, hfm, hs, hle]
      | some ir =>
        rcases ir with ⟨i, r⟩
        have hdest : ((if r.effect.writes = true then [writeLabel p c] else []).any
            (fun x => decide (x < s.level))) = false := by
          cases hwr : r.effect.writes
          · rfl
          · simp [hw, Nat.not_lt_of_ge hle]
        have hread : (if r.effect.reads = true then readLabel p c else 0) ≤ l := by
          cases hrd : r.effect.reads
          · exact Nat.zero_le l
          · simp [hr]
        cases ha : r.action <;> cases ht : s.tainted <;> cases hh : r.highImpact <;>
          simp [step, classify, hfm, hs, ha, ht, hh, hdest, Session.absorb,
                Nat.max_le.mpr ⟨hle, hread⟩, hle]
  · intro s hlt ⟨i, r, hm, hwr⟩
    by_cases hnd : (step p s c).verdict = .deny
    · exact hnd
    · have hle := step_dests hnd l (by simp [classify, hm, hwr, hw])
      exact absurd hle (Nat.not_le_of_lt hlt)

theorem keyed_resource_label : KeyedResourceLabel := by
  intro p c names name hres hname
  have hk : knownLabel p c = resourceLabel p name := by
    simp [knownLabel, hres, hname]
  constructor
  · intro pre rl post hsplit hpre hrl
    have hlab : resourceLabel p name = some rl.label := by
      simp only [resourceLabel, hsplit, List.find?_append]
      rw [List.find?_eq_none.mpr (by simpa using hpre)]
      simp [hrl]
    have hread : readLabel p c = rl.label := by simp [readLabel, hk, hlab]
    have hwrite : writeLabel p c = rl.label := by simp [writeLabel, hk, hlab]
    refine ⟨hread, hwrite, ?_, ?_⟩
    · intro s hlt ⟨i, r, hm, hwr⟩
      by_cases hnd : (step p s c).verdict = .deny
      · exact hnd
      · have hle := step_dests hnd rl.label (by simp [classify, hm, hwr, hwrite])
        exact absurd hle (Nat.not_le_of_lt hlt)
    · intro s ⟨i, r, hm, hrd⟩ hnd
      rw [step_next hnd]
      simp only [Session.absorb, classify, hm, hrd, ↓reduceIte, hread]
      exact Nat.le_max_right _ _
  · intro hnone
    have : resourceLabel p name = none := by
      simp only [resourceLabel]
      rw [List.find?_eq_none.mpr (by simpa using hnone)]
      rfl
    simp [readLabel, writeLabel, hk, this]

private theorem unknown_resource_labels (p : Policy) (c : ToolCall)
    (h : knownLabel p c = none) : readLabel p c = p.top ∧ writeLabel p c = 0 := by
  simp [readLabel, writeLabel, h]

/-- On a well-formed policy no call reads above the top label, which is what makes
"the highest label" in `UnknownResourceIsSafe` mean what it says. -/
private theorem read_label_le_top (p : Policy) (wf : PolicyWF p) (c : ToolCall) :
    readLabel p c ≤ p.top := by
  cases hs : serverOf p c with
  | none => simp [readLabel, knownLabel, serverResource, hs]
  | some sv =>
    cases hres : sv.resource with
    | none => simp [readLabel, knownLabel, serverResource, hs, hres]
    | some res =>
      cases res with
      | flat l =>
        have hlt := wf.flat sv (List.mem_of_find?_eq_some hs) l hres
        simp [readLabel, knownLabel, serverResource, hs, hres, Policy.top]
        exact Nat.le_sub_one_of_lt hlt
      | keys ks =>
        cases hk : resourceName ks c.args with
        | none => simp [readLabel, knownLabel, serverResource, hs, hres, hk]
        | some name =>
          cases hl : p.resources.find? (fun r => decide (Glob (lower r.pat) name)) with
          | none => simp [readLabel, knownLabel, serverResource, hs, hres, hk, resourceLabel, hl]
          | some rl =>
            have hlt := wf.res rl (List.mem_of_find?_eq_some hl)
            simp [readLabel, knownLabel, serverResource, hs, hres, hk, resourceLabel, hl,
                  Policy.top]
            exact Nat.le_sub_one_of_lt hlt

theorem unknown_resource_is_safe : UnknownResourceIsSafe := by
  intro p wf c hu
  obtain ⟨hr, hw⟩ := unknown_resource_labels p c hu
  refine ⟨hr, hw, fun c' => hr ▸ read_label_le_top p wf c', fun _ => hw ▸ Nat.zero_le _, ?_, ?_⟩
  · intro s hpos ⟨i, r, hm, hwr⟩
    by_cases hnd : (step p s c).verdict = .deny
    · exact hnd
    · have hle := step_dests hnd 0 (by simp [classify, hm, hwr, hw])
      exact absurd hle (Nat.not_le_of_lt hpos)
  · intro s ⟨i, r, hm, hrd⟩ hnd
    rw [step_next hnd]
    simp only [Session.absorb, classify, hm, hrd, ↓reduceIte, hr]
    exact Nat.le_max_right _ _

private theorem approval_cannot_leak_cls :
    ∀ (p : Policy) (a : Session → ToolCall → Bool) (s : Session) (cs : List ToolCall),
      ∀ e ∈ run p a s cs, e.decision.verdict = .ask →
        ∀ d ∈ e.decision.cls.dests, e.before.level ≤ d := by
  intro p a s cs e he hv d hdst
  obtain ⟨hd, -⟩ := run_facts p a cs s e he
  rw [hd] at hv hdst
  rw [step_cls] at hdst
  exact step_dests (by rw [hv]; decide) d hdst

theorem approval_cannot_leak : ApprovalCannotLeak := by
  intro p a s cs e he hv d ⟨⟨i, r, hm, hw⟩, hd⟩
  have hdst : d ∈ e.decision.cls.dests := by
    simp [(event_class he hm).2.1, hw, hd]
  exact approval_cannot_leak_cls p a s cs e he hv d hdst

theorem level_monotone : LevelMonotone := by
  intro p a s cs
  constructor
  · intro e he
    obtain ⟨-, -, haft, -⟩ := run_facts p a cs s e he
    rw [haft]
    split
    · rename_i hex
      obtain ⟨hd, hx, -⟩ := run_facts p a cs s e he
      have hnd : e.decision.verdict ≠ .deny := by
        rw [hx] at hex; exact runs_not_deny hex
      rw [hd] at hnd ⊢
      rw [step_next hnd]
      exact Nat.le_max_left _ _
    · exact Nat.le_refl _
  · induction cs generalizing s with
    | nil => exact List.Pairwise.nil
    | cons c cs ih =>
      rw [run_cons]
      refine List.Pairwise.cons (fun e he => ?_) (ih _)
      exact (run_facts p a cs _ e he).2.2.2.1

private theorem no_exfiltration_cls :
    ∀ (p : Policy) (a : Session → ToolCall → Bool) (s : Session) (cs : List ToolCall),
      (∀ e ∈ run p a s cs, e.decision.verdict ≠ .deny →
        ∀ d ∈ e.decision.cls.dests, s.level ≤ d) ∧
      (run p a s cs).Pairwise (fun e₁ e₂ =>
        e₁.executed = true → e₂.decision.verdict ≠ .deny →
          ∀ d ∈ e₂.decision.cls.dests, e₁.decision.cls.readLevel ≤ d) := by
  intro p a s cs
  constructor
  · intro e he hnd d hdst
    obtain ⟨hd, -, -, hle, -⟩ := run_facts p a cs s e he
    rw [hd] at hnd hdst
    rw [step_cls] at hdst
    exact Nat.le_trans hle (step_dests hnd d hdst)
  · induction cs generalizing s with
    | nil => exact List.Pairwise.nil
    | cons c cs ih =>
      rw [run_cons]
      refine List.Pairwise.cons (fun e he hex hnd d hdst => ?_) (ih _)
      obtain ⟨hd, -, -, hle, -⟩ := run_facts p a cs _ e he
      obtain ⟨-, -, hread⟩ := after_facts p s c (a s c)
      have h1 := (hread hex).1
      rw [hd] at hnd hdst
      rw [step_cls] at hdst
      simp only [step_cls]
      exact Nat.le_trans h1 (Nat.le_trans hle (step_dests hnd d hdst))

theorem no_exfiltration : NoExfiltration := by
  intro p a s cs
  obtain ⟨hstart, hpairs⟩ := no_exfiltration_cls p a s cs
  constructor
  · intro e he hnd d ⟨⟨i, r, hm, hw⟩, hd⟩
    have hdest : d ∈ e.decision.cls.dests := by
      simp [(event_class he hm).2.1, hw, hd]
    exact hstart e he hnd d hdest
  · apply hpairs.imp_of_mem
    intro e₁ e₂ h₁ h₂ old hex hnd l d ⟨⟨i₁, r₁, hm₁, hr₁⟩, hl⟩ ⟨⟨i₂, r₂, hm₂, hw₂⟩, hd⟩
    have hrl : e₁.decision.cls.readLevel = l := by
      simpa [hr₁, hl] using (event_class h₁ hm₁).1
    have hdest : d ∈ e₂.decision.cls.dests := by
      simp [(event_class h₂ hm₂).2.1, hw₂, hd]
    rw [← hrl]
    exact old hex hnd d hdest

private theorem no_untrusted_steering_cls :
    ∀ (p : Policy) (a : Session → ToolCall → Bool) (s : Session) (cs : List ToolCall),
      (s.tainted = true → ∀ e ∈ run p a s cs,
        e.decision.cls.highImpact = true → e.decision.verdict ≠ .allow) ∧
      (run p a s cs).Pairwise (fun e₁ e₂ =>
        e₁.executed = true → e₁.decision.cls.untrusted = true →
          e₂.decision.cls.highImpact = true → e₂.decision.verdict ≠ .allow) := by
  intro p a s cs
  constructor
  · intro ht e he hhi hv
    obtain ⟨hd, -, -, -, hte⟩ := run_facts p a cs s e he
    rw [hd] at hv hhi
    rw [step_cls] at hhi
    have := (step_allow hv).2 (hte ht)
    simp_all
  · induction cs generalizing s with
    | nil => exact List.Pairwise.nil
    | cons c cs ih =>
      rw [run_cons]
      refine List.Pairwise.cons (fun e he hex hu hhi hv => ?_) (ih _)
      obtain ⟨hd, -, -, -, hte⟩ := run_facts p a cs _ e he
      obtain ⟨-, -, hread⟩ := after_facts p s c (a s c)
      simp only [step_cls] at hu
      have ht := (hread hex).2 hu
      rw [hd] at hv hhi
      rw [step_cls] at hhi
      have := (step_allow hv).2 (hte ht)
      simp_all

theorem no_untrusted_steering : NoUntrustedSteering := by
  intro p a s cs
  obtain ⟨hstart, hpairs⟩ := no_untrusted_steering_cls p a s cs
  constructor
  · intro ht e he ⟨i, r, hm, hh⟩
    exact hstart ht e he ((event_class he hm).2.2.2.trans hh)
  · apply hpairs.imp_of_mem
    intro e₁ e₂ h₁ h₂ old hex ⟨i₁, r₁, hm₁, hu₁⟩ ⟨i₂, r₂, hm₂, hh₂⟩
    exact old hex ((event_class h₁ hm₁).2.2.1.trans hu₁) ((event_class h₂ hm₂).2.2.2.trans hh₂)

end Guard
