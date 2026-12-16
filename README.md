# server-forge

One command to take a fresh Ubuntu server to a hardened, production-ready baseline — with a guided terminal UI,
a plan you approve before anything changes, and a `doctor` that checks the server against that baseline later.

```
server-forge — answer each question, Enter keeps the value in brackets
Profile: minimal · Components: base admin-user ufw ssh

Plan
  base: apt upgrade, then install: curl wget git vim htop tree unzip jq ca-certificates gnupg chrony
  admin-user: create user alice (bash, group sudo, password from /etc/server-forge/secrets)
  ufw: allow: 22/tcp 2222/tcp (the current SSH port stays open until ssh confirms the new one)
  ssh: write /etc/ssh/sshd_config.d/00-server-forge.conf: port 22 -> 2222, keys only, no root, only alice
Apply this plan? [Y/n]
```

For your shell (zsh, prompt, CLI tools) see the sister project
[server-shell](https://github.com/luispoliveira/server-shell).

## Supported systems

Ubuntu **24.04 LTS** and **26.04 LTS**, x86_64 and arm64, run as **root**. Anything else is refused before any
change. Tested in CI on both releases (systemd containers).

## Install

On the server, as root (e.g. right after the provider gives you `root@IP` with your SSH key):

```sh
sh -c "$(curl -fsSL https://raw.githubusercontent.com/luispoliveira/server-forge/main/tools/install.sh)"
```

This clones the repo into `/opt/server-forge` (or updates it), links `/usr/local/sbin/server-forge`, and starts the
wizard. The wizard uses [gum](https://github.com/charmbracelet/gum) (v2.0.2, downloaded once and checked against a
pinned sha256); without it (no network to GitHub, other architecture) it falls back to plain prompts.

The wizard asks for a profile, the components, and their questions, shows a summary and the plan, and applies only
after you confirm. When it changes the SSH port it asks you to **log in from a new terminal** first; if that fails,
the SSH change is rolled back and the old port stays open.

At the end it prints the admin's sudo password once (if it generated it). It is also in
`/etc/server-forge/secrets` (root only).

## Headless (cloud-init, a second server)

Every answer is saved in `/etc/server-forge/answers.env`. Copy it to another server and run:

```sh
curl -fsSL https://raw.githubusercontent.com/luispoliveira/server-forge/main/tools/install.sh \
  | sh -s -- install --yes --config /root/answers.env
```

`--yes` skips the wizard and the confirmation; the login test is skipped too, so the SSH change relies on the other
guards (the admin has a key, the firewall allows the new port, `sshd -t` passes).

### Answers file

`KEY=value` lines; `#` comments; values may be quoted. It is parsed, never executed. Passwords are never accepted
here: they are generated (or typed in the wizard) and kept in `/etc/server-forge/secrets`.

| Key | Default | Meaning |
|---|---|---|
| `SF_PROFILE` | `minimal` | `minimal`, `web`, `docker-host` or `db` |
| `SF_COMPONENTS` | from the profile | space-separated components; replaces the profile selection |
| `SF_HOSTNAME` | current | hostname |
| `SF_TIMEZONE` | current | e.g. `Europe/Lisbon` |
| `SF_ADMIN_USER` | — (required) | admin user: sudo with password, the only user allowed over SSH |
| `SF_ADMIN_PUBKEY` | — | public key for the admin; root's `authorized_keys` are copied too |
| `SF_SSH_PORT` | `2222` | SSH port |
| `SF_UFW_ALLOW` | — | extra firewall rules, e.g. `80/tcp 443/tcp` |

## Commands

```
server-forge install [--config FILE] [--yes]   wizard, plan, confirm, apply
server-forge plan    [--config FILE] [--yes]   show what install would change; changes nothing
server-forge doctor                            PASS/FAIL per check of every installed component
server-forge update                            git pull, then re-apply the installed components (no questions)
server-forge uninstall [component]             remove installed components (access is never reopened)
server-forge list                              components, profiles, what is installed
```

## Components

| Component | What it does |
|---|---|
| `base` | `apt upgrade`; installs curl, wget, git, vim, htop, tree, unzip, jq, ca-certificates, gnupg, chrony; sets hostname (and `/etc/hosts`), timezone; enables chrony |
| `admin-user` | creates the admin user in group `sudo` (password required for sudo); merges your key and root's keys into its `authorized_keys` |
| `ufw` | default deny incoming / allow outgoing; allows the current SSH port, the new one and `SF_UFW_ALLOW`; enables UFW |
| `ssh` | writes `/etc/ssh/sshd_config.d/00-server-forge.conf`: port, no root, no passwords, only the admin, `MaxAuthTries 3`, `LogLevel VERBOSE`; keeps OpenSSH's default (post-quantum) algorithms; reloads sshd, asks for a login test, then closes the old port |

All four are in every profile. More components (CrowdSec, unattended-upgrades, auditd/lynis, Docker, NGINX + certbot,
Zabbix agent 2, PostgreSQL, Redis, Node via mise + PM2, restic backups, Tailscale) are on the
[roadmap](docs/ROADMAP.md).

`uninstall` never removes `base`, `admin-user`, `ufw` or `ssh`: undoing them would reopen the server.

## What it writes

- `/opt/server-forge` (the clone) and `/usr/local/sbin/server-forge`
- `/etc/server-forge/answers.env` and `/etc/server-forge/secrets` (both 0600)
- `/var/lib/server-forge/state` (installed components, firewall rules it added)
- `/var/log/server-forge.log` (full output of every apply, 0600)
- the system changes listed per component above

## Development

See [CLAUDE.md](CLAUDE.md). Short version: `tests/run.sh` (Docker, network) and `BASE=ubuntu:26.04 tests/run.sh`.

## License

MIT
