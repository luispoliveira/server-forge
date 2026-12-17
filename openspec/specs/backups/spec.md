# backups Specification

## Purpose

Copy the server's configuration, homes, web files and PostgreSQL databases every night to an SFTP storage box with
restic, encrypted with a password kept off the server, and let `doctor` tell when backups stopped.

## Requirements

### Requirement: Backup answers
`backups` (no profile) SHALL require `SF_BACKUP_HOST` and `SF_BACKUP_USER`; `SF_BACKUP_PORT` SHALL default to `23` and
`SF_BACKUP_REPO` to `server-forge/<hostname>`. `SF_BACKUP_PATHS` SHALL be empty or absolute paths separated by spaces.
Invalid or missing answers SHALL stop the run before any change.

#### Scenario: Missing host
- **WHEN** `install --yes` selects `backups` without `SF_BACKUP_HOST`
- **THEN** it exits ≠ 0 and nothing changes

#### Scenario: Relative extra path
- **WHEN** `SF_BACKUP_PATHS="srv/data"` is answered
- **THEN** it exits ≠ 0 and nothing changes

### Requirement: Dedicated SSH key
`backups` SHALL generate an ed25519 key for root used only for the backups, once, and SHALL NOT change root's SSH
config or `known_hosts`. Its public key SHALL be printed on the terminal in the run that generated it.

#### Scenario: Key stable
- **WHEN** `backups` is applied twice
- **THEN** the key is the same after both runs and root's `~/.ssh/config` and `~/.ssh/known_hosts` are unchanged

### Requirement: Repository password
The restic repository password SHALL be generated once into the secrets file as `BACKUP_PASSWORD`, printed once with
a warning to keep it off the server, and SHALL NOT appear in the log, the answers file or any unit file.

#### Scenario: Shown once
- **WHEN** `backups` is applied twice
- **THEN** the password is printed only by the first run, is the same after both, and is not in the log

### Requirement: Repository initialisation
On a terminal, `install` SHALL show the public key, wait for the owner to confirm it was added to the box, and
initialise the repository when it does not exist. When there is no terminal or the box cannot be reached, `install`
SHALL warn and succeed, and the first backup run SHALL initialise the repository.

#### Scenario: Box reachable
- **WHEN** `backups` is applied on a terminal and the key is authorised on the box
- **THEN** the repository exists on the box after the run

#### Scenario: Headless
- **WHEN** `install --yes` applies `backups` and the key is not authorised yet
- **THEN** it exits 0 with a warning, and after the key is authorised the next backup run creates the repository and a
  snapshot

### Requirement: What is backed up
Each run SHALL back up those of `/etc /home /root /var/www /opt /var/backups` that exist, plus `SF_BACKUP_PATHS`. When
PostgreSQL is installed it SHALL first dump every database to `/var/backups/postgresql` (0600); a failed dump SHALL
fail the run without taking a snapshot.

#### Scenario: Database in the snapshot
- **WHEN** PostgreSQL has database `app` and a backup runs
- **THEN** the latest snapshot holds `/var/backups/postgresql` with `app`'s data

#### Scenario: Dump fails
- **WHEN** PostgreSQL is installed but not running and a backup runs
- **THEN** the run fails and no new snapshot exists

### Requirement: Schedule and retention
A systemd timer SHALL run the backup daily at 02:30 (up to 15 minutes later, catching up a missed run after boot).
Each run SHALL keep 7 daily, 4 weekly and 6 monthly snapshots and SHALL prune unused data on Sundays.

#### Scenario: Timer
- **WHEN** `backups` is applied
- **THEN** `server-forge-backup.timer` is enabled with the next run at 02:30–02:45

#### Scenario: Retention
- **WHEN** a run finds 9 daily snapshots of the last 9 days
- **THEN** 7 daily snapshots remain afterwards

### Requirement: Backup doctor and uninstall
`doctor` SHALL check that the timer is enabled and fail when the latest snapshot is older than 48 hours or there is
none. `uninstall backups` SHALL remove the timer, service and script, and keep the key, `BACKUP_PASSWORD` and the
remote repository, saying so.

#### Scenario: Stale backups
- **WHEN** the latest snapshot is 3 days old
- **THEN** `doctor` reports a failure for backups

#### Scenario: Uninstall keeps the password
- **WHEN** `uninstall backups` runs
- **THEN** the timer is gone and `BACKUP_PASSWORD` is still in the secrets file
