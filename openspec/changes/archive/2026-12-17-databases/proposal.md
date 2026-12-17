# Proposal

## Why

First half of phase 4 of `docs/ROADMAP.md`: the `db` profile installs only the base and server-shell; it has no
database and no cache.

## What Changes

- New component `postgresql` (profile `db`): distro PostgreSQL (16 on 24.04, 18 on 26.04), localhost only, memory
  settings from the server's RAM, and optionally one application database with its own role and generated password.
- New component `redis` (profile `db`): distro Redis, localhost only, generated `requirepass`, `maxmemory` 10% of RAM
  with `allkeys-lru`.
- New answer key `SF_POSTGRES_DB` (empty = no application database).
- New secrets `POSTGRES_<DB>_PASSWORD` and `REDIS_PASSWORD`, each shown once, in the run that generated it.
- The run order gains `postgresql redis` after `nginx`.

## Capabilities

### New Capabilities
- `database`: PostgreSQL server, tuning and the optional application database.
- `key-value-store`: Redis with a password and a memory limit.

### Modified Capabilities
- `cli`: run order and the `db` profile selection.

## Impact

- `components/postgresql.sh`, `components/redis.sh` (new), `bin/server-forge`, `tests/`, `README.md`,
  `docs/ROADMAP.md`.
- No new downloads: both come from the Ubuntu archive (Redis from universe on 26.04).
- Change `node-backups` depends on this one (its `pg_dump` hook and its `cli` delta).

## Open Questions

None. Decided with the owner on 2026-12-17 (explore session); see design.md.
