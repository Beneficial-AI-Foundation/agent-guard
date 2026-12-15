import Challenge.Definitions.Guard.Spec.Safety

namespace Guard

/-- In enforce mode, if the first rule that matches a tool call says deny, the call is denied and never runs, whatever was called before it and whoever answers the approval requests. The Python gateway is trusted to pass every call to the decision and to follow its answer. -/
theorem deny_rule_always_denies : DenyRuleAlwaysDenies := sorry

/-- In enforce mode, a tool call that no rule matches is denied and never runs. The Python gateway is trusted to pass every call to the decision and to follow its answer. -/
theorem unmatched_denied : UnmatchedDenied := sorry

/-- In enforce mode, if the first rule that matches a tool call says ask, the call is never allowed outright: it runs only if the person asked approves it. The Python gateway is trusted to pass every call to the decision and to follow its answer. -/
theorem ask_rule_needs_person : AskRuleNeedsPerson := sorry

/-- A tool call is allowed without asking a person only if the first rule that matches it says allow. -/
theorem allow_needs_allow_rule : AllowNeedsAllowRule := sorry

end Guard
