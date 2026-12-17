# Tasks

## 1. postgresql (database)

- [x] 1.1 Tests first: `tests/test_postgresql.sh` for every scenario in `specs/database` (versions per release, loopback only, tuning values, second run without restart, `SF_POSTGRES_DB` created/invalid/empty/renamed, role without secret, URL printed once and absent from the log, doctor, uninstall keeps `/var/lib/postgresql`); confirm they fail
- [x] 1.2 `components/postgresql.sh` and `postgresql` in `ORDER`; verify 1.1 passes on 24.04 and 26.04
- [x] 1.3 `README.md`: component, `SF_POSTGRES_DB`, the secret and its URL, overriding tuning with `conf.d/zz-*.conf`, no access from containers; verify the documented commands match the tests

## 2. redis (key-value-store)

- [x] 2.1 Tests first: `tests/test_redis.sh` for every scenario in `specs/key-value-store` (loopback only, auth required, password stable and shown once, maxmemory and policy, `redis.conf` unchanged on the second run, doctor, uninstall removes the secret); confirm they fail
- [x] 2.2 `components/redis.sh` and `redis` in `ORDER`; verify 2.1 passes on 24.04 and 26.04 (check the 26.04 package name and paths first)
- [x] 2.3 `README.md`: component, `REDIS_PASSWORD`, memory limit and policy; verify against the tests

## 3. Profile and integration

- [x] 3.1 Tests first: `Profile db` scenario in `tests/test_cli.sh` and the `list`/wizard expectations in `tests/test_wizard.sh`; confirm they fail, then set `PROFILES="db"` on both components and verify they pass
- [x] 3.2 Tick `postgresql` and `redis` in `docs/ROADMAP.md` with `_(change databases)_`
- [x] 3.3 `shellcheck -S warning -x -P SCRIPTDIR …`, `tests/run.sh` and `BASE=ubuntu:26.04 tests/run.sh` clean and green
