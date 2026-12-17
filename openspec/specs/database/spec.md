# database Specification

## Purpose

Give the server a PostgreSQL from the Ubuntu archive that only local processes can reach, sized to the server's
memory, with an optional application database whose password server-forge generates.

## Requirements

### Requirement: Distro PostgreSQL on localhost
`postgresql` (profile `db`) SHALL install PostgreSQL from the Ubuntu archive (16 on 24.04, 18 on 26.04) and SHALL
listen on the loopback addresses only.

#### Scenario: Each release
- **WHEN** `postgresql` is applied on 24.04 or 26.04
- **THEN** the service is active with the release's major version and port 5432 listens on loopback only

### Requirement: Memory settings from RAM
`postgresql` SHALL set `shared_buffers` to 1/4 of RAM, `effective_cache_size` to 3/4, `maintenance_work_mem` to 1/16
(at most 2GB) and `work_mem` to 1/256 (at least 4MB), without editing the main `postgresql.conf`.

#### Scenario: Values applied
- **WHEN** `postgresql` is applied
- **THEN** `SHOW shared_buffers` reports 1/4 of `MemTotal` (rounded to MB)

#### Scenario: Second run
- **WHEN** `install` runs again with the same answers
- **THEN** no file changes and PostgreSQL is not restarted

### Requirement: Optional application database
`SF_POSTGRES_DB` (default empty) SHALL, when set, create a login role and a database of that name owned by it, with a
generated password kept in the secrets file as `POSTGRES_<DB>_PASSWORD` (upper case). An invalid name, `postgres`, or
`template0`/`template1` SHALL stop the run before any change.

#### Scenario: Database created
- **WHEN** `SF_POSTGRES_DB=app` is applied
- **THEN** role `app` can log in on 127.0.0.1 with the secret `POSTGRES_APP_PASSWORD` and owns database `app`

#### Scenario: Invalid name
- **WHEN** `SF_POSTGRES_DB=App-1` is answered
- **THEN** it exits ≠ 0 and nothing changes

#### Scenario: No database
- **WHEN** `SF_POSTGRES_DB` is empty
- **THEN** no role or database is created and no secret is written

### Requirement: Password shown once
The generated database password SHALL be printed on the terminal once, as a `postgresql://` URL to 127.0.0.1, in the
run that generated it, and SHALL NOT be written to the log or the answers file.

#### Scenario: Two runs
- **WHEN** `SF_POSTGRES_DB=app` is applied twice
- **THEN** the URL is printed only by the first run, the password is the same after both, and it is not in the log

### Requirement: Existing data is never dropped
A role that exists without its secret SHALL stop validation instead of getting a new password. Changing
`SF_POSTGRES_DB` SHALL create the new database and keep the old one, its role and its secret.

#### Scenario: Role made by hand
- **WHEN** role `app` exists, `POSTGRES_APP_PASSWORD` is not in the secrets file and `SF_POSTGRES_DB=app` is answered
- **THEN** it exits ≠ 0 and the role's password is unchanged

#### Scenario: Database renamed in the answers
- **WHEN** `SF_POSTGRES_DB=app` was applied and a later run has `SF_POSTGRES_DB=shop`
- **THEN** databases `app` and `shop` both exist

### Requirement: PostgreSQL doctor and uninstall
`doctor` SHALL check that PostgreSQL is active, listens on loopback only and, when `SF_POSTGRES_DB` is set, that its
role logs in with its secret. `uninstall postgresql` SHALL remove the packages without purging, so the data directory,
the roles and the secrets stay.

#### Scenario: Uninstall keeps data
- **WHEN** `uninstall postgresql` runs
- **THEN** the service is gone and `/var/lib/postgresql` still exists
