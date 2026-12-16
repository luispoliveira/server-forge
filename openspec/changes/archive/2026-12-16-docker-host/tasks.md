# Tasks

## 1. docker (containers)

- [x] 1.1 Spike: run `dockerd` in the test container on 24.04 and 26.04; adjust `tests/run.sh`/`Dockerfile` (likely a volume for `/var/lib/docker`, removed with the container)
- [x] 1.2 Tests first: `tests/test_docker.sh` for every scenario in `specs/containers`; confirm they fail
- [x] 1.3 `components/docker.sh` (repository key sha256, packages, `daemon.json`, group, validate, plan, doctor, uninstall) and `docker` in `ORDER`; make 1.2 pass

## 2. Skip and server-shell (cli, user-shell, wizard)

- [x] 2.1 Tests first: skip, password shown before server-shell, order, `update`, `doctor`, `uninstall`, using a stub installer through `SF_SERVER_SHELL_URL`; confirm they fail
- [x] 2.2 `skip_<component>` in `bin/server-forge`, answers loaded in `cmd_uninstall`; make the skip tests pass
- [x] 2.3 `components/server-shell.sh` and `server-shell` last in `ORDER`; make 2.1 pass

## 3. Docs and full suite

- [x] 3.1 Update `tests/test_wizard.sh` and `tests/test_cli.sh` expectations for the new components (tests before 3.2)
- [x] 3.2 `README.md`: components, profiles, what changes on the server, terminal requirement of server-shell, docker group risk, how to publish a port on purpose
- [x] 3.3 Tick `docker` and `server-shell` in `docs/ROADMAP.md` with `_(change docker-host)_`
- [x] 3.4 shellcheck, `tests/run.sh` and `BASE=ubuntu:26.04 tests/run.sh` clean and green; one manual run of the real server-shell install on a terminal
