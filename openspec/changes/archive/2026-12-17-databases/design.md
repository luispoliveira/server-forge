# Design

## Context

See proposal.md - Why. Facts this design relies on:
- Ubuntu's `postgresql.conf` ends with `include_dir = 'conf.d'` and listens on `localhost` by default; the
  `postgres` superuser uses peer authentication, so it needs no password.
- Ubuntu's `redis.conf` binds to `127.0.0.1 -::1` with `protected-mode yes` and has no include directory. Redis keeps
  the last value of a directive, so an `include` at the end of the file overrides what comes before.
- Secrets already have a home: `secret_get`/`secret_set` in `/etc/server-forge/secrets` (0600). Zabbix's PSK shows
  how to print a value once on fd 3 and never in the log.

## Goals / Non-Goals

**Goals:** a PostgreSQL and a Redis that only local processes can reach, with passwords nobody had to invent.

**Non-Goals:** remote access, replication, PgBouncer, extensions, several application databases, Valkey, and
reaching these services from Docker containers (they would need to listen on the `docker0` address; documented as a
limitation, `docker-host` + `db` is not solved here).

## Decisions

- **Profiles:** both components are in `db` only (owner). An all-in-one server picks them with `SF_COMPONENTS`.
- **Run order:** `… docker nginx postgresql redis zabbix-agent server-shell`. Before `zabbix-agent` and
  `server-shell` for no strong reason other than keeping system services together; `node-backups` appends after.
- **Tuning in a drop-in** `/etc/postgresql/<v>/main/conf.d/server-forge.conf`, from `MemTotal`:
  `shared_buffers` = RAM/4, `effective_cache_size` = RAM×3/4, `maintenance_work_mem` = RAM/16 (max 2GB),
  `work_mem` = RAM/256 (min 4MB). Values in MB. `listen_addresses = 'localhost'` set again there so a hand edit of
  the main file cannot open it. Reload is not enough for `shared_buffers`: restart only when the file content changed.
- **One optional application database** (owner): `SF_POSTGRES_DB` (default empty). When set, a role and a database
  with that name, the role owning the database, login with a generated password (`gen_password`), `scram-sha-256`
  (the default on both releases). Valid names: `^[a-z_][a-z0-9_]{0,62}$`, not `postgres` or `template0/1`.
- **Changing `SF_POSTGRES_DB` never drops anything:** the new database is created; the old one, its role and its
  secret stay. Same on uninstall: the package is removed, not purged, so `/var/lib/postgresql` stays.
- **Secret per database** `POSTGRES_<DB>_PASSWORD` (name upper-cased). Shown once, as a connection URL
  `postgresql://<db>:<pw>@127.0.0.1:5432/<db>`, on fd 3 in the run that generated it. If the role already exists but
  the secret does not (role made by hand), validation fails instead of resetting someone's password. Validation can
  only see roles while PostgreSQL runs, so apply checks again before generating the secret and stops the same way.
- **`apt_get` waits for systemd** (`wait_systemd` in `lib/common.sh`, all components): on 26.04 installing PostgreSQL
  upgrades `libc6`, whose postinst re-executes systemd; for a few seconds `systemctl` fails with "Connection
  refused". After every successful `apt_get`, wait (up to 30 s) until `systemctl` answers.
- **Uninstall stops the service first** (`systemctl disable --now`): `apt-get remove` of `postgresql-<v>` or
  `redis-server` leaves the server running.
- **Redis config by include:** append one line `include /etc/redis/server-forge.conf` to `redis.conf` (only if
  missing) and write that file (`redis:redis`, 0640): `bind 127.0.0.1 -::1`, `protected-mode yes`, `requirepass`,
  `maxmemory` = RAM/10 (min 64mb), `maxmemory-policy allkeys-lru`. Alternative rejected: editing directives in place
  in `redis.conf` (more sed, breaks on package config updates).
- **`REDIS_PASSWORD`** generated once, kept on later runs, shown once. `uninstall redis` removes the package, the
  include line, the file and the secret.
- **Doctor:** service active, listening on loopback only (`ss -ltnH`), and for PostgreSQL the application role can
  log in with its secret; for Redis `PING` with `REDISCLI_AUTH` answers `PONG` and `maxmemory` is set.

## Risks / Trade-offs

- [26.04 ships Redis from universe; the package or its paths may differ from 24.04] → the tests run on both
  releases; adjust paths in the component, not the spec.
- [RAM-based values on a server that also runs Docker or Node] → conservative fractions; the owner can override with
  a later file in `conf.d` (alphabetical order, `zz-*.conf`), stated in the README.
- [A restart of PostgreSQL drops connections] → only when the tuning file changed, so a second run does not restart.
- [Containers cannot reach 127.0.0.1 on the host] → documented in the README as a limitation.
