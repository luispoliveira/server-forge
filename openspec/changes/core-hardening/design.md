## Context

Source: the Obsidian note "Configurações de Servidores - 2026" (Ubuntu 24.04 guide) and the owner's answers
of 2026-12-16. Research for 2027 (Ubuntu 26.04 release notes, Ubuntu bug 2069041, OpenSSH PQ page,
Docker/Zabbix/CrowdSec docs) is summarised in `docs/ROADMAP.md`.

## Goals / Non-Goals

Goals: one command, a plan before any change, idempotent runs, `doctor` that checks the server against the
guide, no lockout. Non-goals: other distros, running from the laptop over SSH, email alerts, reopening access
on uninstall.

## Decisions

1. **Bash + gum, plain fallback.** gum v2.0.2 is downloaded from the GitHub release into
   `/opt/server-forge/.cache/gum` and checked against the sha256 pinned in `lib/ui.sh`. Any failure (no network,
   wrong hash, unknown arch) falls back to plain prompts read from `/dev/tty`, with a one-line notice. Two UI
   paths are the cost of never blocking an install on a download.
2. **Answers file is parsed, not sourced.** `KEY=value` lines with keys `SF_[A-Z0-9_]+`; values may be wrapped
   in single or double quotes, no expansion. The installer runs as root, so a config file must never execute.
3. **Secrets apart.** `SF_ADMIN_PASSWORD` is generated (24 alphanumerics) unless typed in the wizard, written to
   `/etc/server-forge/secrets` (root, 0600) and printed once at the end. A headless run generates it.
   An answers file holding a key that ends in `_PASSWORD` is refused.
4. **Component contract.** `components/<name>.sh` declares `DESCRIPTION=`, `PROFILES=` (read with `sed`, not
   sourced) and defines `ask_<name>`, `plan_<name>`, `apply_<name>`, `doctor_<name>` and optional
   `uninstall_<name>`. The run order is the `ORDER` list in `bin/server-forge`:
   `base admin-user ufw ssh`. Order matters: the firewall opens the new SSH port before sshd moves to it.
5. **SSH port by drop-in, not by socket override.** Ubuntu 24.04+ ships `sshd-socket-generator`, which turns
   `Port` from `sshd_config(.d)` into `ssh.socket` `ListenStream` after `systemctl daemon-reload` (Ubuntu bug
   2069041). The 2026 guide's socket override is therefore not needed: one file
   `/etc/ssh/sshd_config.d/00-server-forge.conf` holds the port and the hardening. It sorts before
   `50-cloud-init.conf`, and sshd keeps the first value it reads, so ours wins. No `KexAlgorithms`/`Ciphers`
   lines: OpenSSH 9.6 (24.04) and 10.2 (26.04) already prefer the post-quantum hybrids, and a pinned list goes stale.
   `LogLevel VERBOSE` logs key fingerprints (useful for CrowdSec later).
6. **Lockout guards (ssh).** Before writing: the admin user must exist with a non-empty `authorized_keys`, and if
   UFW is active it must allow the new port; otherwise abort with nothing written. After writing: `sshd -t`; on
   failure the drop-in is removed. After the reload, an interactive run asks the user to log in from a new
   terminal; "no" rolls the drop-in back and restores the previous port. A headless run skips the question.
   Only after this does the firewall rule for the old port get deleted.
7. **Firewall keeps the current port open.** `ufw` allows both the port sshd listens on now (`sshd -T`) and
   `SF_SSH_PORT`, so a failed `ssh` step can never close the way in. Extra rules come from `SF_UFW_ALLOW`.
   Established connections survive `ufw enable` (ufw's before.rules accept ESTABLISHED).
8. **Admin keys.** `SF_ADMIN_PUBKEY` (optional) plus root's `authorized_keys` are merged into the admin's
   `authorized_keys`, no duplicate lines. Sudo with password (Ubuntu 26.04 uses sudo-rs; both read
   `/etc/sudoers.d`, but group `sudo` membership is all that is needed).
9. **Time sync.** `chrony` is installed (default on fresh 26.04, replaces systemd-timesyncd on 24.04).
10. **Uninstall never reopens access.** `base`, `admin-user`, `ssh` and `ufw` are protected: `uninstall` leaves
    them installed and in the state, and prints that they are protected. `uninstall <protected>` exits ≠ 0 with
    that message. No component of this change removes packages.
11. **State.** `/var/lib/server-forge/state`, lines `component <name>`; the answers used are the answers file.
    `update` = `git pull --ff-only` + `apply` of the components in the state with the saved answers, no questions.
12. **Tests in a systemd container.** `Dockerfile` builds Ubuntu 24.04/26.04 with systemd as PID 1 and the
    working tree committed into `/src` (as in server-shell). Tests run with `--privileged --cgroupns=host` so
    UFW and `ssh.socket` behave as on a VM. CI: shellcheck + matrix 24.04/26.04 on GitHub Actions.

## Risks / Trade-offs

- [The container is not a VM] → AppArmor and real reboots are not covered; lynis and a manual VM run before each
  release cover the gap.
- [Two UI paths] → both are driven by the same `ui_*` functions; the plain path runs in every CI test.
- [Headless run skips the login check] → it still requires keys and `sshd -t` to pass before changing anything.
