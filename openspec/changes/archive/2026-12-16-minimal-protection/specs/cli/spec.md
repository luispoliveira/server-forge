# Spec Delta

## MODIFIED Requirements

### Requirement: Profiles and selection
`SF_PROFILE` SHALL be one of `minimal`, `web`, `docker-host`, `db` (default `minimal`) and select the components whose `PROFILES` list it. `SF_COMPONENTS`, when set, SHALL replace the profile selection. An unknown profile or component SHALL exit ≠ 0 before changing anything. Components run in the fixed order `base admin-user ufw ssh crowdsec unattended-upgrades audit`, whatever order they were given in.

#### Scenario: Profile minimal
- **WHEN** `SF_PROFILE=minimal` and no `SF_COMPONENTS`
- **THEN** the selection is `base admin-user ufw ssh crowdsec unattended-upgrades audit`

#### Scenario: Explicit components keep the fixed order
- **WHEN** `SF_COMPONENTS="ssh base"`
- **THEN** `base` runs before `ssh`

#### Scenario: Protection runs after access
- **WHEN** `SF_COMPONENTS="audit crowdsec ssh"`
- **THEN** the run order is `ssh crowdsec audit`

### Requirement: doctor
`doctor` SHALL run the checks of every installed component and print one line per check: `PASS`, `FAIL`, `SKIP` (check not possible here, e.g. in a container), `WARN` (needs attention, not broken) or `INFO` (a value to show). It SHALL exit ≠ 0 when any check prints `FAIL` or when there is no state; `SKIP`, `WARN` and `INFO` lines SHALL NOT change the exit code.

#### Scenario: Drift detected
- **WHEN** after a `minimal` install `PermitRootLogin yes` is put in a drop-in that sorts before ours and sshd is reloaded
- **THEN** `doctor` prints a FAIL line for root login and exits ≠ 0

#### Scenario: Warnings only
- **WHEN** every check passes and `doctor` prints only WARN and INFO lines besides PASS
- **THEN** `doctor` exits 0

### Requirement: Idempotence
A second `install` with the same answers SHALL finish with exit 0, change no file content, and add no duplicate firewall rule, `authorized_keys` line or state line. Logs and audit reports are records of a run, not configuration, and MAY change.

#### Scenario: Second run
- **WHEN** `install --yes --config answers.env` runs twice
- **THEN** the second run exits 0, `ufw status numbered` and `authorized_keys` are identical to after the first run

## ADDED Requirements

### Requirement: Failed uninstall is reported
When a component's uninstall fails, `uninstall` SHALL print a FAIL line for it with the last lines of its output, SHALL exit ≠ 0 and SHALL keep the component in the state.

#### Scenario: A file cannot be removed
- **WHEN** `server-forge uninstall unattended-upgrades` cannot remove its drop-in
- **THEN** it prints a FAIL line for `unattended-upgrades`, exits ≠ 0 and the component stays installed
