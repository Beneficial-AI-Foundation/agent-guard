import Guard.Spec.Glob
import Guard.Impl.Glob
import Guard.Proofs.Glob
import Guard.Spec.Safety
import Guard.Proofs.Safety
import Guard.Wire.Validate
import Guard.Rulesets.FrontierRisk

/-!
# Guard

The proved decision behind AgentGuard.

* `Guard.Spec`   – short, readable definitions of what rules mean (what reviewers read).
* `Guard.Impl`   – the glob matcher that runs (everything else runs the spec's own definitions).
* `Guard.Proofs` – the matcher agrees with the spec, and the safety theorems stated in
  `Guard.Spec.Safety` hold.
* `Guard.Wire`   – JSON decoding and rule-file validation.
* `Guard.Rulesets` – ready-made rule lists with proofs of what they guarantee
  (`FrontierRisk`: the FLI AI Safety Index / AIR-Bench template).
-/

namespace Guard

/-- Version of the decision core, reported by `guard-worker --info`. -/
def version : String := "0.0.1"

/-- Names of the proved safety theorems, reported by `guard-worker --info`. -/
def theorems : List String :=
  [ "impl_eq_spec", "run_matches_step", "executed_only_if_allowed", "unmatched_denied",
    "deny_rule_always_denies", "ask_rule_needs_person", "allow_needs_allow_rule",
    "safe_allow_allowed", "safe_ask_asked", "absorbs_what_it_reads",
    "no_exfiltration", "level_monotone", "no_untrusted_steering", "approval_cannot_leak",
    "kill_switch", "stopped_sticky",
    "unlisted_server_names_nothing", "flat_server_label", "keyed_resource_label",
    "unknown_resource_is_safe",
    "capability_needs_declaration", "unlisted_server_has_no_caps",
    "name_rules_unchanged" ]

end Guard
