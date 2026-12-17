# Tasks

Start after change `docker-host` is applied.

## 1. nginx (web-server)

- [x] 1.1 Tests first: `tests/test_nginx.sh` for every scenario in `specs/web-server`; confirm they fail
- [x] 1.2 `components/nginx.sh` and `nginx` in `ORDER`; make 1.1 pass on both releases

## 2. zabbix-agent (monitoring)

- [x] 2.1 Tests first: `tests/test_zabbix.sh` for every scenario in `specs/monitoring`; confirm they fail
- [x] 2.2 `components/zabbix-agent.sh` (pinned key, versions, config, PSK, UFW rule) and `zabbix-agent` in `ORDER`; make 2.1 pass

## 3. Docs and full suite

- [x] 3.1 Update `tests/test_wizard.sh` and `tests/test_cli.sh` expectations (tests before 3.2)
- [x] 3.2 `README.md`: components, profiles, `SF_ZABBIX_*`, what changes on the server, how to include the headers snippet, registering the PSK in Zabbix
- [x] 3.3 Tick `nginx` and `zabbix-agent` in `docs/ROADMAP.md` with `_(change web-monitoring)_`
- [x] 3.4 shellcheck, `tests/run.sh` and `BASE=ubuntu:26.04 tests/run.sh` clean and green
