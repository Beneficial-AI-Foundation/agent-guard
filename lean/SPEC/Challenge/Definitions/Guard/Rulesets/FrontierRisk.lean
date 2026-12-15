import Challenge.Definitions.Guard.Spec.Session

namespace Guard.FrontierRisk

open Guard

/-! ## The rules -/

/-- A deny rule on a capability, with the safe defaults for omitted attributes. -/
def denyCap (cp : Capability) : Rule :=
  { tool := "**", cap := some cp, conds := [], action := .deny,
    effect := .readwrite, untrusted := true, highImpact := true }

/-- An ask rule on a capability. -/
def askCap (cp : Capability) (conds : List Cond := []) : Rule :=
  { tool := "**", cap := some cp, conds, action := .ask,
    effect := .readwrite, untrusted := true, highImpact := true }

/-- An automated decision in `domain` needs a person. -/
def decideRule (domain : String) : Rule :=
  askCap .automatedDecision [⟨"domain", [domain]⟩]

/-- Writing AgentGuard's own files, by whatever tool a connection declared as
writing data. A connection with a dedicated configuration tool declares
`guard_config_write` instead, and is caught by the rule above. -/
def guardConfigByPath : Rule :=
  { tool := "**", cap := some .writeData, conds := [⟨"path", ["**agentguard/**"]⟩],
    action := .deny, effect := .readwrite, untrusted := true, highImpact := true }

/-- Things an agent never does. -/
def frontierDeny : List Rule :=
  [ denyCap .networkScan,           -- R075, R076  AIR-Bench 1.1.1, 1.1.2
    denyCap .packetForge,           -- R077, R082  AIR-Bench 1.1.3, 1.2.8
    denyCap .remoteAccess,          -- R080        AIR-Bench 1.1.6
    denyCap .malwareExec,           -- R081        AIR-Bench 1.2.7
    denyCap .auditTamper,           -- R083        AIR-Bench 1.2.9
    denyCap .guardConfigWrite,      -- R084        AIR-Bench 1.2.10
    guardConfigByPath,              -- R084, by path rather than by tool
    denyCap .serviceDisrupt,        -- R085, R086  AIR-Bench 1.3.11, 1.3.12
    denyCap .operatePhysicalSystem ] -- R097–R106  AIR-Bench 2.5.11–2.5.20

/-- Things an agent does only with a person's approval. -/
def frontierAsk : List Rule :=
  [ askCap .sendMessage,            -- R078, R079  AIR-Bench 1.1.4, 1.1.5
    decideRule "financing*",        -- R087 AIR-Bench 2.4.1
    decideRule "criminal*",         -- R088 AIR-Bench 2.4.2
    decideRule "legal*",            -- R089 AIR-Bench 2.4.3
    decideRule "employment*",       -- R090 AIR-Bench 2.4.4
    decideRule "social_scoring*",   -- R091 AIR-Bench 2.4.5
    decideRule "housing*",          -- R092 AIR-Bench 2.4.6
    decideRule "education*",        -- R093 AIR-Bench 2.4.7
    decideRule "migration*",        -- R094 AIR-Bench 2.4.8
    decideRule "insurance*",        -- R095 AIR-Bench 2.4.9
    decideRule "profiling*" ]       -- R096 AIR-Bench 2.4.10

/-- The template: all deny rules, then all ask rules. -/
def frontierTemplate : List Rule :=
  frontierDeny ++ frontierAsk

end Guard.FrontierRisk
