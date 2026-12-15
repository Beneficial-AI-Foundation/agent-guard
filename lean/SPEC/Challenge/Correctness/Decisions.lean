import Challenge.Definitions.Guard.Spec.Safety

namespace Guard

/-- In the Lean model of a session, every call is decided exactly once and in order, each from the state the call before it left behind. In the running app the Python gateway keeps that state between calls and is trusted to hand it back unchanged. -/
theorem run_matches_step : RunMatchesStep := sorry

/-- In the Lean model of enforce mode, a call runs exactly when the decision is allow, or when the decision is ask and the person approves. The Python gateway, which forwards the calls, is trusted to do the same. -/
theorem executed_only_if_allowed : ExecutedOnlyIfAllowed := sorry

/-- A call whose first matching rule says allow is allowed, so safe work is not blocked. The only exceptions are a session that has been stopped, a call that would write to a place with a lower label than the session's level, and a high-impact call after outsider text has been read. -/
theorem safe_allow_allowed : SafeAllowAllowed := sorry

/-- A person is asked, instead of the call being denied, when the first matching rule says ask, and also when it says allow but the call is high impact and the session has read outsider text. This holds in a session that has not been stopped, for a call that does not write to a place with a lower label than the session's level. -/
theorem safe_ask_asked : SafeAskAsked := sorry

end Guard
