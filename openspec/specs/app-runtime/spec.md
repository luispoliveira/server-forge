# app-runtime Specification

## Purpose

Keep the admin user's Node apps running and bring them back after a reboot, with PM2 on top of the Node that
server-shell installs.

## Requirements

### Requirement: PM2 for the admin user
`node` (profile `web`) SHALL make `pm2` available to the admin user through mise, without changing server-shell's
files and without installing another Node.

#### Scenario: pm2 on the admin's PATH
- **WHEN** `node` is applied on a server with server-shell installed
- **THEN** `pm2 --version` works in the admin's login shell and server-shell's mise config is unchanged

### Requirement: PM2 at boot
`node` SHALL enable a systemd unit that starts the admin's PM2 at boot and resurrects its saved process list, and that
keeps working after mise moves Node or PM2 to a newer version.

#### Scenario: Unit active
- **WHEN** `node` is applied
- **THEN** `pm2-<admin>.service` is enabled and active, and `pm2 ping` as the admin answers

#### Scenario: Node upgraded
- **WHEN** a newer Node patch is installed with mise and the old one is removed
- **THEN** restarting the unit succeeds

#### Scenario: PM2 upgraded
- **WHEN** `install` (or `update`) installs another PM2 version while apps run, saved or not
- **THEN** the running apps are saved and the unit is restarted, so the daemon runs the new PM2 with the same apps

### Requirement: Needs server-shell
Validation SHALL fail when `server-shell` is neither installed nor selected. When server-shell is not installed and is
skipped in this run, `node` SHALL be skipped with a reason and SHALL NOT be recorded in the state.

#### Scenario: Headless first install
- **WHEN** `install --yes --config answers.env` selects `server-shell` and `node` on a fresh server
- **THEN** it exits 0, prints `SKIP node` with the reason, and the state has no `component node`

#### Scenario: Headless after server-shell
- **WHEN** server-shell is installed and `install --yes` selects `node`
- **THEN** `node` is applied

#### Scenario: server-shell missing
- **WHEN** `SF_COMPONENTS="node"` on a server without server-shell
- **THEN** it exits ≠ 0 before any change

### Requirement: Node doctor and uninstall
`doctor` SHALL check that the PM2 unit is enabled and active and that `pm2 ping` answers. `uninstall node` SHALL stop
and remove the unit and server-forge's mise config, and leave server-shell, mise and Node in place.

#### Scenario: Uninstall
- **WHEN** `uninstall node` runs
- **THEN** the unit is gone and `node --version` still works for the admin
