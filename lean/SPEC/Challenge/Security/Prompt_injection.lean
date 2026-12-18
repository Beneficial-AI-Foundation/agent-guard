import Challenge.Definitions.Guard.Spec.Safety

namespace Guard

/-- In enforce mode, once a session has read text written by outsiders, no high-impact call is allowed without asking a person. Outsider text means that a call ran whose first matching rule marks its source as untrusted, or that the session was already marked when it started. High impact is also what the first matching rule says, so this is only as good as those marks in the rule file. -/
theorem no_untrusted_steering : NoUntrustedSteering := sorry

end Guard
