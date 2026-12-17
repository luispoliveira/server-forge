# key-value-store Specification

## Purpose

Give the server a Redis from the Ubuntu archive that only local processes can reach, protected by a generated
password and limited to a share of the server's memory.

## Requirements

### Requirement: Distro Redis on localhost
`redis` (profile `db`) SHALL install Redis from the Ubuntu archive and SHALL listen on the loopback addresses only,
with protected mode on.

#### Scenario: Each release
- **WHEN** `redis` is applied on 24.04 or 26.04
- **THEN** the service is active and port 6379 listens on loopback only

### Requirement: Generated password
`redis` SHALL require a password generated once and kept in the secrets file as `REDIS_PASSWORD`, printed on the
terminal once in the run that generated it and never written to the log.

#### Scenario: Without password
- **WHEN** a client sends `PING` without authenticating
- **THEN** Redis answers with an authentication error

#### Scenario: Two runs
- **WHEN** `redis` is applied twice
- **THEN** the password is the same after both, printed only by the first run, and not in the log

### Requirement: Memory limit
`redis` SHALL set `maxmemory` to 1/10 of RAM (at least 64mb) and `maxmemory-policy` to `allkeys-lru`.

#### Scenario: Limit applied
- **WHEN** `redis` is applied
- **THEN** `CONFIG GET maxmemory` reports 1/10 of `MemTotal` (or 64mb when that is larger) and the policy is
  `allkeys-lru`

### Requirement: Redis idempotence
A second `install` with the same answers SHALL change no file content, including the main `redis.conf`.

#### Scenario: Second run
- **WHEN** `install` runs again
- **THEN** `redis.conf` and server-forge's Redis file have the same content as after the first run

### Requirement: Redis doctor and uninstall
`doctor` SHALL check that Redis is active, listens on loopback only, answers `PONG` with `REDIS_PASSWORD` and has a
`maxmemory`. `uninstall redis` SHALL remove the package, server-forge's Redis configuration and `REDIS_PASSWORD`.

#### Scenario: Uninstall
- **WHEN** `uninstall redis` runs
- **THEN** the service is gone and `REDIS_PASSWORD` is no longer in the secrets file
