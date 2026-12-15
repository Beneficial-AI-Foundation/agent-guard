import Challenge.Definitions.Guard.Spec.Safety

namespace Guard

/-- The pattern matcher that runs gives the same answer as the written definition of patterns, for every pattern and every text: two stars match any characters, one star any characters except a slash, a question mark one character except a slash, and every other character only itself. -/
theorem impl_eq_spec : ImplEqSpec := sorry

/-- A rule that names no capability applies to a call exactly when its pattern matches the call's full name (server, dot, tool) and all its conditions hold. For deny and ask rules a condition holds if the argument is missing or any of its values matches; for allow rules, only if the argument is present and every value matches. -/
theorem name_rules_unchanged : NameRulesUnchanged := sorry

end Guard
