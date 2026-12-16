## MODIFIED Requirements

### Requirement: Profiles and selection
`SF_PROFILE` SHALL be one of `minimal`, `web`, `docker-host`, `db` (default `minimal`) and select the components whose `PROFILES` list it. `SF_COMPONENTS`, when set, SHALL replace the profile selection. An unknown profile or component SHALL exit ≠ 0 before changing anything. Components run in the fixed order `base admin-user ufw ssh crowdsec unattended-upgrades audit docker server-shell`, whatever order they were given in.

#### Scenario: Profile minimal
- **WHEN** `SF_PROFILE=minimal` and no `SF_COMPONENTS`
- **THEN** the selection is `base admin-user ufw ssh crowdsec unattended-upgrades audit`

#### Scenario: Explicit components keep the fixed order
- **WHEN** `SF_COMPONENTS="ssh base"`
- **THEN** `base` runs before `ssh`

#### Scenario: Protection runs after access
- **WHEN** `SF_COMPONENTS="audit crowdsec ssh"`
- **THEN** the run order is `ssh crowdsec audit`

#### Scenario: Profile docker-host
- **WHEN** `SF_PROFILE=docker-host` and no `SF_COMPONENTS`
- **THEN** the selection is the `minimal` components followed by `docker server-shell`

## ADDED Requirements

### Requirement: Skipped components
A component that cannot run in the current mode SHALL be reported with a `SKIP` line and its reason, in the plan and
when applying, SHALL change nothing, SHALL NOT be recorded in the state and SHALL NOT make the run fail.

#### Scenario: Skip does not stop the run
- **WHEN** one selected component is skipped
- **THEN** the others are applied and the exit code is 0
