# Tasks

Start after change `databases` is applied and archived.

## 1. node (app-runtime)

- [ ] 1.1 Test stub: a server-shell installer for `SF_SERVER_SHELL_URL` that installs mise from its release and links a config with `node = "26"`, as server-shell does; verify `node --version` works for the admin in a test container
- [ ] 1.2 Tests first: `tests/test_node.sh` for every scenario in `specs/app-runtime` (pm2 on PATH, server-shell's config unchanged, unit enabled/active, `pm2 ping`, restart after a Node patch change, headless skip, headless after server-shell, missing server-shell, doctor, uninstall); confirm they fail
- [ ] 1.3 `components/node.sh` (`PROFILES="web"`, conf.d file, own `pm2-<admin>.service`, skip and validation) and `node` in `ORDER`; verify 1.2 passes on 24.04 and 26.04
- [ ] 1.4 `README.md`: component, the server-shell requirement and the headless skip, `pm2 save` to keep apps, `mise prune` after uninstall; verify against the tests

## 2. backups

- [ ] 2.1 Test fixture: a second sshd on localhost in the test container with a `box` user (SFTP), and a check that 24.04's restic accepts `-o sftp.args`; verify `restic init` against it by hand in the container
- [ ] 2.2 Tests first: `tests/test_backups.sh` for every scenario in `specs/backups` (answers, key stable and root's SSH files unchanged, password once and not in the log, terminal init, headless warn then first run inits, paths, PostgreSQL dump in the snapshot, failed dump means no snapshot, timer schedule, retention with faked snapshot times, doctor stale/none, uninstall keeps key and password); confirm they fail
- [ ] 2.3 `components/backups.sh` (`PROFILES=""`, answers, key, password, init) and the backup script it installs; `backups` in `ORDER`; verify 2.2 passes on 24.04 and 26.04
- [ ] 2.4 `README.md`: component, `SF_BACKUP_*`, adding the key to a storage box, keeping `BACKUP_PASSWORD` off the server, what is and is not backed up (Docker volumes), how to restore with plain restic; verify the restore command against the test repository

## 3. Profile and integration

- [ ] 3.1 Tests first: `Profile web` and `Backups run last` scenarios in `tests/test_cli.sh`, `list`/wizard expectations in `tests/test_wizard.sh`; confirm they fail before 1.3/2.3 land, pass after
- [ ] 3.2 `docs/ROADMAP.md`: rewrite the `node` item (Node 26 from server-shell; the component is PM2 with its own unit) and tick `node` and `backups` with `_(change node-backups)_`
- [ ] 3.3 `shellcheck -S warning -x -P SCRIPTDIR …`, `tests/run.sh` and `BASE=ubuntu:26.04 tests/run.sh` clean and green
