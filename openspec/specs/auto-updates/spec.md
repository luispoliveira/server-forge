# auto-updates Specification

## Purpose

Apply security updates without the owner, reboot at a chosen time when an update needs it, and let `doctor` show
whether updates run and whether a reboot is pending.

## Requirements

### Requirement: Security origins only
`unattended-upgrades` SHALL install the `unattended-upgrades` package, enable the daily apt update and unattended
upgrade, and allow only the release's security origins: `<codename>-security` and the ESM apps and infra security
origins. It SHALL configure no mail. It SHALL write its settings to its own apt drop-in and SHALL NOT edit
`50unattended-upgrades`.

#### Scenario: Only security origins
- **WHEN** `unattended-upgrades` has been applied
- **THEN** `apt-config dump` lists `Unattended-Upgrade::Allowed-Origins` with only the security origins for the release's codename, `APT::Periodic::Unattended-Upgrade` is `1`, and `Unattended-Upgrade::Mail` is empty or absent

#### Scenario: Dry run works
- **WHEN** `unattended-upgrades` has been applied
- **THEN** `unattended-upgrade --dry-run` exits 0

### Requirement: Automatic reboot
`SF_UPGRADES_REBOOT` (`yes` or `no`, default `yes`) SHALL turn the automatic reboot on or off.
`SF_UPGRADES_REBOOT_TIME` (`HH:MM`, 24-hour, default `04:00`, server timezone) SHALL set when the reboot happens.
Both SHALL be validated before any change.

#### Scenario: Defaults
- **WHEN** neither key is set and `unattended-upgrades` has been applied
- **THEN** `apt-config dump` shows `Unattended-Upgrade::Automatic-Reboot "true"` and `Unattended-Upgrade::Automatic-Reboot-Time "04:00"`

#### Scenario: Reboot off
- **WHEN** `SF_UPGRADES_REBOOT=no`
- **THEN** `apt-config dump` shows `Unattended-Upgrade::Automatic-Reboot "false"`

#### Scenario: Invalid time
- **WHEN** `SF_UPGRADES_REBOOT_TIME=25:00` or `SF_UPGRADES_REBOOT=maybe`
- **THEN** the run exits ≠ 0 at validation and no file is changed

### Requirement: Idempotent upgrades apply
A second apply with the same answers SHALL change no file content.

#### Scenario: Second run
- **WHEN** `install --yes --config answers.env` runs twice with `unattended-upgrades` selected
- **THEN** the drop-in is byte-identical after the second run

### Requirement: Upgrades doctor
`doctor` SHALL check that the drop-in is in place and that the unattended-upgrade apt timers are enabled. It SHALL
print a non-failing `WARN` line when `/var/run/reboot-required` exists.

#### Scenario: Reboot pending
- **WHEN** `/var/run/reboot-required` exists
- **THEN** `doctor` prints a WARN line saying a reboot is required, and that line alone does not make it exit ≠ 0

#### Scenario: Drop-in removed
- **WHEN** the drop-in is deleted after install
- **THEN** `doctor` prints a FAIL line for unattended upgrades and exits ≠ 0

### Requirement: Upgrades uninstall
`uninstall unattended-upgrades` SHALL remove only server-forge's drop-in. The `unattended-upgrades` package and
Ubuntu's own configuration SHALL stay, so the server keeps Ubuntu's default security updates.

#### Scenario: Uninstall keeps Ubuntu defaults
- **WHEN** `server-forge uninstall unattended-upgrades` runs
- **THEN** the drop-in is gone and `dpkg -s unattended-upgrades` still succeeds
