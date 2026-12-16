# auditing Specification

## Purpose

Keep an audit trail of security-relevant changes on the server (auditd) and a recurring hardening score (lynis) that
`doctor` shows with its age.

## Requirements

### Requirement: auditd with server-forge rules
`audit` SHALL install `auditd` and enable it. It SHALL install one rules file kept in server-forge's repo that watches,
each under a key starting with `sf-`: changes to `/etc/passwd`, `/etc/group`, `/etc/shadow`, `/etc/gshadow`, sudoers
(`/etc/sudoers` and `/etc/sudoers.d/`), the SSH server configuration (`/etc/ssh/sshd_config` and
`/etc/ssh/sshd_config.d/`), `/etc/server-forge/`, the login records, and changes to the system time. It SHALL load
the rules and SHALL NOT make the rules immutable.

#### Scenario: Rules installed
- **WHEN** `audit` has been applied
- **THEN** `dpkg -s auditd` succeeds and the rules file is in `/etc/audit/rules.d/`, byte-identical to the copy in the repo

#### Scenario: Rules loaded
- **WHEN** `audit` has been applied on a machine where auditd runs (not a container)
- **THEN** `auditctl -l` lists watches with `sf-` keys for `/etc/shadow` and `/etc/ssh/sshd_config.d`

### Requirement: Lynis on apply
`audit` SHALL install `lynis` from the distribution and run a full `lynis audit system` once at the end of its apply,
so a report with a hardening index exists right after install.

#### Scenario: Report after install
- **WHEN** `audit` has been applied
- **THEN** `/var/log/lynis-report.dat` exists and contains a `hardening_index=` line with a number from 0 to 100

### Requirement: Monthly lynis
`audit` SHALL install and enable a systemd timer that runs `lynis audit system` once a month, persistent across
downtime.

#### Scenario: Timer enabled
- **WHEN** `audit` has been applied
- **THEN** the lynis timer is enabled and `systemctl list-timers` shows its next run

### Requirement: Idempotent audit apply
A second apply with the same answers SHALL change no rules or unit file content and SHALL add no duplicate rule.

#### Scenario: Second run
- **WHEN** `install --yes --config answers.env` runs twice with `audit` selected
- **THEN** the rules file and the lynis unit files are byte-identical after the second run

### Requirement: Audit doctor
`doctor` SHALL check that auditd is active and that the `sf-` rules are loaded, and that the lynis timer is enabled.
It SHALL print an `INFO` line with the last hardening index and the report's age in days. It SHALL print a
non-failing `WARN` line when there is no report or the report is older than 40 days.

#### Scenario: Hardening index shown
- **WHEN** `doctor` runs after an `audit` install
- **THEN** it prints an INFO line with the hardening index from `/var/log/lynis-report.dat` and the report's age

#### Scenario: Stale report
- **WHEN** the lynis report is older than 40 days
- **THEN** `doctor` prints a WARN line about the stale report, and that line alone does not make it exit ≠ 0

#### Scenario: Container
- **WHEN** `doctor` runs inside a container, where the kernel audit system is not available
- **THEN** it prints SKIP lines for the auditd checks, not FAIL

#### Scenario: Timer disabled
- **WHEN** the lynis timer is disabled after install
- **THEN** `doctor` prints a FAIL line for the lynis timer and exits ≠ 0

### Requirement: Audit uninstall
`uninstall audit` SHALL remove the server-forge rules file and the lynis timer and service, and remove (not purge) `auditd` and
`lynis`. It SHALL leave existing logs and reports in `/var/log` in place.

#### Scenario: Uninstall keeps logs
- **WHEN** `server-forge uninstall audit` runs after an install with a lynis report
- **THEN** `dpkg-query -W -f '${db:Status-Status}' auditd` is no longer `installed`, the timer is gone, and `/var/log/lynis-report.dat` still exists
