# Spec Delta

## MODIFIED Requirements

### Requirement: Profiles and selection
`SF_PROFILE` SHALL be one of `minimal`, `web`, `docker-host`, `db` (default `minimal`) and select the components whose `PROFILES` list it. `SF_COMPONENTS`, when set, SHALL replace the profile selection. An unknown profile or component SHALL exit ≠ 0 before changing anything. Components run in the fixed order `base admin-user ufw ssh tailscale crowdsec unattended-upgrades audit docker nginx postgresql redis zabbix-agent server-shell node backups`, whatever order they were given in.

#### Scenario: Profile minimal
- **WHEN** `SF_PROFILE=minimal` and no `SF_COMPONENTS`
- **THEN** the selection is `base admin-user ufw ssh crowdsec unattended-upgrades audit`

#### Scenario: Explicit components keep the fixed order
- **WHEN** `SF_COMPONENTS="ssh base"`
- **THEN** `base` runs before `ssh`

#### Scenario: Protection runs after access
- **WHEN** `SF_COMPONENTS="audit crowdsec ssh"`
- **THEN** the run order is `ssh crowdsec audit`

#### Scenario: Tailnet right after SSH
- **WHEN** `SF_COMPONENTS="crowdsec tailscale ssh ufw"`
- **THEN** the run order is `ufw ssh tailscale crowdsec`

#### Scenario: Profile docker-host
- **WHEN** `SF_PROFILE=docker-host` and no `SF_COMPONENTS`
- **THEN** the selection is the `minimal` components followed by `docker nginx server-shell`

#### Scenario: Profile web
- **WHEN** `SF_PROFILE=web` and no `SF_COMPONENTS`
- **THEN** the selection is the `minimal` components followed by `nginx server-shell node`

#### Scenario: Profile db
- **WHEN** `SF_PROFILE=db` and no `SF_COMPONENTS`
- **THEN** the selection is the `minimal` components followed by `postgresql redis server-shell`

#### Scenario: Backups run last
- **WHEN** `SF_COMPONENTS="backups postgresql"`
- **THEN** the run order is `postgresql backups`
