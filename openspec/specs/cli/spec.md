# cli Specification

## Purpose

Define the bootstrap and the server-forge command: subcommands, answers file, profiles, plan/apply flow, state, update, uninstall and doctor.

## Requirements

### Requirement: Supported systems
`server-forge` SHALL run only as root on Ubuntu 24.04 or 26.04 (`ID=ubuntu`, `VERSION_ID` 24.04 or 26.04 in `/etc/os-release`). On any other system, or without root, every subcommand except `list` and `help` SHALL exit ≠ 0 with a message naming the requirement, before changing anything.

#### Scenario: Unsupported release
- **WHEN** `server-forge plan` runs on Ubuntu 22.04
- **THEN** it exits ≠ 0, the message names Ubuntu 24.04 and 26.04, and no file is written

#### Scenario: Not root
- **WHEN** a non-root user runs `server-forge install --yes --config answers.env`
- **THEN** it exits ≠ 0 and the message says root is required

### Requirement: Bootstrap
`tools/install.sh` SHALL, as root, clone `SERVER_FORGE_REPO` (default the GitHub repo) into `/opt/server-forge`, or run `git pull --ff-only` there when the clone exists, link `/usr/local/sbin/server-forge` to `bin/server-forge`, and run `server-forge install` with its own arguments. It SHALL install `git` with apt when missing.

#### Scenario: Second bootstrap
- **WHEN** the bootstrap runs on a server that already has `/opt/server-forge`
- **THEN** it pulls instead of cloning and the link points to the same file

### Requirement: Subcommands
`bin/server-forge` SHALL accept `install`, `plan`, `doctor`, `update`, `uninstall [component]`, `list` and `help`. An unknown subcommand, an unknown option or an extra argument SHALL print the usage and exit ≠ 0 without changing anything.

#### Scenario: Unknown subcommand
- **WHEN** `server-forge frobnicate` runs
- **THEN** the usage is printed and the exit is ≠ 0

### Requirement: Answers file
`--config FILE` SHALL read `KEY=value` lines; blank lines and lines starting with `#` are ignored; keys SHALL match `SF_[A-Z0-9_]+`; a value wrapped in matching single or double quotes is unwrapped; no shell expansion SHALL happen. A malformed line, or a key ending in `_PASSWORD`, SHALL make the run exit ≠ 0 naming the line, before changing anything. `install` SHALL save the answers it used to `/etc/server-forge/answers.env` (mode 0600).

#### Scenario: Command substitution is not run
- **WHEN** the file has `SF_HOSTNAME=$(touch /tmp/pwned)`
- **THEN** `/tmp/pwned` does not exist and the hostname answer is the literal text

#### Scenario: Password in the answers file
- **WHEN** the file has `SF_ADMIN_PASSWORD=x`
- **THEN** the run exits ≠ 0 and the message names the line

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

### Requirement: Plan before apply
`plan` SHALL print, per selected component, the changes it would make, and SHALL NOT change the system. `install` SHALL print the same plan and, on a terminal without `--yes`, ask for confirmation before applying; "no" exits 0 without changes. With `--yes` it SHALL apply without asking, and `--yes` without `--config` SHALL exit ≠ 0 when the answers needed by the selection are missing.

#### Scenario: Plan changes nothing
- **WHEN** `server-forge plan --config answers.env` runs on a fresh server
- **THEN** `/var/lib/server-forge/state` and `/etc/ssh/sshd_config.d/00-server-forge.conf` do not exist afterwards

### Requirement: Idempotence
A second `install` with the same answers SHALL finish with exit 0, change no file content, and add no duplicate firewall rule, `authorized_keys` line or state line. Logs and audit reports are records of a run, not configuration, and MAY change.

#### Scenario: Second run
- **WHEN** `install --yes --config answers.env` runs twice
- **THEN** the second run exits 0, `ufw status numbered` and `authorized_keys` are identical to after the first run

### Requirement: State and list
After applying a component, `install` SHALL record `component <name>` once in `/var/lib/server-forge/state`. `list` SHALL print every component with its description, its profiles and whether it is installed.

#### Scenario: list after install
- **WHEN** `list` runs after a `minimal` install
- **THEN** each of `base admin-user ufw ssh` is shown as installed

### Requirement: doctor
`doctor` SHALL run the checks of every installed component and print one line per check: `PASS`, `FAIL`, `SKIP` (check not possible here, e.g. in a container), `WARN` (needs attention, not broken) or `INFO` (a value to show). It SHALL exit ≠ 0 when any check prints `FAIL` or when there is no state; `SKIP`, `WARN` and `INFO` lines SHALL NOT change the exit code.

#### Scenario: Drift detected
- **WHEN** after a `minimal` install `PermitRootLogin yes` is put in a drop-in that sorts before ours and sshd is reloaded
- **THEN** `doctor` prints a FAIL line for root login and exits ≠ 0

#### Scenario: Warnings only
- **WHEN** every check passes and `doctor` prints only WARN and INFO lines besides PASS
- **THEN** `doctor` exits 0

### Requirement: update
`update` SHALL run `git pull --ff-only` in `/opt/server-forge` and then apply, without questions and with the saved answers, only the components in the state. A failed pull SHALL exit ≠ 0 without applying anything.

#### Scenario: Local changes in the clone
- **WHEN** the clone has local changes that block the pull
- **THEN** `update` exits ≠ 0 and the state is unchanged

### Requirement: uninstall never reopens access
`base`, `admin-user`, `ssh` and `ufw` are protected. `uninstall` without a name SHALL uninstall every non-protected installed component and print that the protected ones are left in place; `uninstall <protected>` SHALL exit ≠ 0 with that message and change nothing.

#### Scenario: Uninstall the SSH hardening
- **WHEN** `server-forge uninstall ssh` runs
- **THEN** it exits ≠ 0, the drop-in is still there and root login stays disabled

### Requirement: Failed uninstall is reported
When a component's uninstall fails, `uninstall` SHALL print a FAIL line for it with the last lines of its output, SHALL exit ≠ 0 and SHALL keep the component in the state.

#### Scenario: A file cannot be removed
- **WHEN** `server-forge uninstall unattended-upgrades` cannot remove its drop-in
- **THEN** it prints a FAIL line for `unattended-upgrades`, exits ≠ 0 and the component stays installed

### Requirement: Skipped components
A component that cannot run in the current mode SHALL be reported with a `SKIP` line and its reason, in the plan and
when applying, SHALL change nothing, SHALL NOT be recorded in the state and SHALL NOT make the run fail.

#### Scenario: Skip does not stop the run
- **WHEN** one selected component is skipped
- **THEN** the others are applied and the exit code is 0
