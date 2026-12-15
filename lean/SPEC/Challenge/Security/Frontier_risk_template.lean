import Challenge.Definitions.Guard.Rulesets.FrontierRisk

namespace Guard.FrontierRisk

open Guard

/-- For a rule file whose list of rules starts with the optional frontier-risk template: in enforce mode, a call that one of the template's deny rules matches is denied and never runs, whatever rules come after the template. Those rules match tools that a connection declares as scanning networks, forging packets, logging in to machines, running unsandboxed code, disrupting services, changing audit records, writing AgentGuard's configuration or operating physical systems. They also match tools declared as writing data when a path argument contains agentguard/ or there is no path argument. Tools that are not declared are not matched. The Python gateway is trusted to pass every call to the decision and to follow its answer. -/
theorem template_deny_never_runs (p : Policy) (rest : List Rule)
    (hp : p.rules = frontierTemplate ++ rest) :
    ∀ approve s cs, ∀ e ∈ run p approve s cs, (∃ r ∈ frontierDeny, r.Applies p e.call) →
      e.decision.verdict = .deny ∧ e.executed = false := sorry

/-- For a rule file whose list of rules starts with the optional frontier-risk template: in enforce mode, a call that any rule of the template matches is never allowed outright and runs only if a person approves it, whatever rules come after the template. Besides the deny rules, the template matches tools that a connection declares as sending messages, and tools declared as making automated decisions about people when the domain argument is missing or is in one of ten areas (it starts with a word such as employment, housing or insurance and has no slash). The Python gateway is trusted to pass every call to the decision and to follow its answer. -/
theorem template_needs_person (p : Policy) (rest : List Rule)
    (hp : p.rules = frontierTemplate ++ rest) :
    ∀ approve s cs, ∀ e ∈ run p approve s cs, (∃ r ∈ frontierTemplate, r.Applies p e.call) →
      e.decision.verdict ≠ .allow ∧
        (e.executed = true → approve e.before e.call = true) := sorry

end Guard.FrontierRisk
