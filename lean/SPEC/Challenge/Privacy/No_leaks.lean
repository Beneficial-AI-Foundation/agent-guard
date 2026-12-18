import Challenge.Definitions.Guard.Spec.Safety

namespace Guard

/-- In enforce mode, no call that is allowed, or shown to a person for approval, writes to a place with a lower label than anything an earlier call in the session read, or than the session's level when it started. For example, after a private repository has been read, nothing is written to a public one. Whether a call reads or writes comes from the first rule that matches it, and the label from the rule file, for a whole resource such as a repository. The contents are not inspected. -/
theorem no_exfiltration : NoExfiltration := sorry

/-- A call that is shown to a person for approval never writes to a place with a lower label than the session's level at that moment, so approving it cannot cause a leak under the labels in the rule file. -/
theorem approval_cannot_leak : ApprovalCannotLeak := sorry

end Guard
