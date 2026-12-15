import Challenge.Definitions.Guard.Spec.Safety

namespace Guard

/-- The confidentiality level of a session never goes down, neither during a call nor from one call to the next, so nothing an agent does in a session can lower it. -/
theorem level_monotone : LevelMonotone := sorry

/-- When a call that some rule matches is not denied, the session state it leads to if it runs is exactly what that first matching rule says: the level rises to the label of what the call reads, if it reads, and no further; and the session is marked as having read outsider text if it already was or if the rule marks the source as untrusted. -/
theorem absorbs_what_it_reads : AbsorbsWhatItReads := sorry

end Guard
