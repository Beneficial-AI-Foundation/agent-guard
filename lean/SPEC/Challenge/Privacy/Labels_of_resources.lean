import Challenge.Definitions.Guard.Spec.Safety

namespace Guard

/-- For a connection that names what a call touches by its arguments (such as owner and repo), the first resources entry that matches the name, compared in lower case, gives the label for both reading and writing. A call that writes, according to its first matching rule, is denied if that label is below the session's level; a call that reads and is not denied leads, if it runs, to a session level of at least that label. If no entry matches the name, reading counts as the highest label and writing as the lowest. -/
theorem keyed_resource_label : KeyedResourceLabel := sorry

/-- For a connection declared with one label for all its data, every call reads and writes at that label, whatever its arguments are. While the session's level is not above that label, such a call never raises it above the label and is never denied as a leak. Once the level is above the label, a call that writes, according to its first matching rule, is denied. -/
theorem flat_server_label : FlatServerLabel := sorry

/-- If the rule file gives no label for what a call touches, reading counts as the highest label, which no other call can read above, and writing as the lowest. So if its first matching rule says the call writes, it is denied in any session above the lowest level; if the rule says it reads and the call is not denied, it leads, if it runs, to a session level of at least the highest label. This assumes a well-formed rule file: it lists at least one label, and every label it gives to a resource or connection is one of those. -/
theorem unknown_resource_is_safe : UnknownResourceIsSafe := sorry

/-- A call to a server that the rule file does not list has no known label: nothing is assumed about a connection that was not declared. -/
theorem unlisted_server_names_nothing : UnlistedServerNamesNothing := sorry

end Guard
