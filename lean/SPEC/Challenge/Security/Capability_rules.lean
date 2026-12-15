import Challenge.Definitions.Guard.Spec.Safety

namespace Guard

/-- A rule that selects tools by capability, such as sending a message, never applies to a tool whose connection does not declare that capability for it in the rule file. So such a rule also gives no protection against a tool that was not declared. -/
theorem capability_needs_declaration : CapabilityNeedsDeclaration := sorry

/-- A server that the rule file does not list has no capabilities, so no rule that selects by capability applies to its tools. -/
theorem unlisted_server_has_no_caps : UnlistedServerHasNoCaps := sorry

end Guard
