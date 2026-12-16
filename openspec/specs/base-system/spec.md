# base-system Specification

## Purpose

Define the base of every server: packages, hostname, timezone and time sync.

## Requirements

### Requirement: Base packages
`base` SHALL run `apt-get update` and a non-interactive upgrade, then install `curl wget git vim htop tree unzip jq ca-certificates gnupg chrony`. It SHALL NOT install `apt-transport-https` or `software-properties-common` (obsolete on 24.04+).

#### Scenario: Packages present
- **WHEN** `base` has been applied
- **THEN** `dpkg -s jq chrony` succeeds

### Requirement: Hostname and timezone
`base` SHALL set the hostname to `SF_HOSTNAME` and the timezone to `SF_TIMEZONE`; both default to the server's current values. An unknown timezone SHALL stop the run before changing anything.

#### Scenario: Unknown timezone
- **WHEN** `SF_TIMEZONE=Mars/Olympus`
- **THEN** the run exits ≠ 0 at validation and the timezone is unchanged

### Requirement: Time sync
`base` SHALL enable and start `chrony`. `doctor` SHALL check that `chrony` is active, that the timezone and the hostname match the answers.

#### Scenario: chrony stopped
- **WHEN** `chrony` is stopped after install
- **THEN** `doctor` prints a FAIL line for time sync

#### Scenario: Container
- **WHEN** the chrony unit was skipped by its own conditions (Ubuntu 26.04 skips it in containers: the host keeps the clock)
- **THEN** `doctor` prints a SKIP line for time sync, not a FAIL
