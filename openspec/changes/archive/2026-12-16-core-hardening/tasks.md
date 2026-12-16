## 1. Repository and test harness

- [x] 1.1 `Dockerfile` (Ubuntu 24.04/26.04, systemd PID 1, openssh-server, working tree committed into `/src`), `tests/helpers.sh` (assertions, run-in-container helpers), `tests/run.sh` (build, start privileged container, run a test file, clean up)
- [x] 1.2 `.github/workflows/ci.yml`: shellcheck job + matrix 24.04/26.04 running every `tests/*.sh`

## 2. CLI engine (cli)

- [x] 2.1 Tests `tests/test_cli.sh`: usage/unknown subcommand, unsupported system, not root, answers parser (quotes, comments, no expansion, malformed line, `_PASSWORD` key), profile/component selection and fixed order, `plan` changes nothing, `list` without state, `doctor`/`update` without state
- [x] 2.2 `lib/common.sh` (log, die, os check, answers parse/save, state, secrets) and `bin/server-forge` (subcommands, selection, plan/apply flow) until 2.1 passes
- [x] 2.3 Tests `tests/test_bootstrap.sh`: clone, second run pulls, link, args passed through
- [x] 2.4 `tools/install.sh` until 2.3 passes

## 3. Wizard (wizard)

- [x] 3.1 Tests `tests/test_wizard.sh`: gum download failure and checksum mismatch fall back to plain; plain wizard driven through a pty (`script`) answers profile/components/questions with saved defaults
- [x] 3.2 `lib/ui.sh` (gum fetch + verify, `ui_*` with plain fallback) and the wizard flow in `bin/server-forge` until 3.1 passes

## 4. Components (base-system, admin-access, firewall)

- [x] 4.1 Tests `tests/test_apply.sh`: headless minimal install → packages, hostname, timezone, chrony, admin user/keys/sudo group, UFW rules (old + new SSH port), sshd effective config and listening port; second run idempotent; secrets file (0600, printed once, kept); `doctor` passes then fails after drift (root login, ufw disable, chrony stop); `uninstall ssh` refused; invalid timezone/port/ufw rule/pubkey stop at validation
- [x] 4.2 Tests `tests/test_lockout.sh`: no keys anywhere → nothing written; UFW active without the new port → ssh aborts; `sshd -t` failure removes the drop-in; login check "no" rolls back
- [x] 4.3 `components/base.sh`, `components/admin-user.sh`, `components/ufw.sh`, `components/ssh.sh` until 4.1 and 4.2 pass

## 5. Docs

- [x] 5.1 `README.md` (install, wizard, headless answers file, commands, what it changes, supported systems) and `docs/ROADMAP.md` phase 1 ticked
