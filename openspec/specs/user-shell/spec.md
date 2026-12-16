# user-shell Specification

## Purpose

Give the admin user the owner's shell (server-shell) by running its own installer, only when someone at a terminal
can answer its sudo prompt, and keep it updated with `server-forge update`.

## Requirements

### Requirement: server-shell for the admin user
`server-shell` (profiles `web`, `docker-host`, `db`) SHALL, on a terminal without `--yes`, run server-shell's
`install.sh` as `SF_ADMIN_USER` with `--profile server`. server-forge SHALL NOT copy server-shell's code or grant
passwordless sudo.

#### Scenario: Interactive install
- **WHEN** `install` runs on a terminal and the plan is confirmed
- **THEN** server-shell runs as the admin user and `component server-shell` is recorded

#### Scenario: Missing admin
- **WHEN** the admin user does not exist and `admin-user` is not selected
- **THEN** validation fails before any change

### Requirement: Skipped without a terminal
When server-shell is not installed yet and the run has `--yes` or no terminal, the component SHALL be skipped with a
reason saying to run `server-forge install` on a terminal, and SHALL NOT be recorded in the state.

#### Scenario: Headless install
- **WHEN** `install --yes --config answers.env` runs with the `docker-host` profile
- **THEN** it exits 0, prints `SKIP server-shell` with the reason, and the state has no `component server-shell`

### Requirement: Password available when sudo asks
When the admin password was generated in this run and server-shell is about to run, the password SHALL be printed on
the terminal before server-shell starts, and SHALL NOT be written to the log.

#### Scenario: First install
- **WHEN** a password is generated and server-shell runs in the same run
- **THEN** the password is on screen before the first sudo prompt and absent from the log

### Requirement: Later runs, doctor and uninstall
When `server-shell` is in the state, `update` SHALL run `server-shell update` as the admin instead of the installer,
and `install` SHALL leave it unchanged (so a second `install` changes no file). `doctor` SHALL check with `server-shell doctor` as the admin. `uninstall server-shell` SHALL run
`server-shell uninstall` as the admin and leave the system packages.

#### Scenario: update
- **WHEN** `server-forge update` runs on a server with server-shell installed
- **THEN** `server-shell update` runs as the admin

#### Scenario: Second install
- **WHEN** `install` runs again on a server with server-shell installed
- **THEN** server-shell is neither reinstalled nor updated

#### Scenario: Uninstall
- **WHEN** `uninstall server-shell` runs
- **THEN** `server-shell uninstall` runs as the admin and the state line is gone
