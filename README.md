# server-forge

One command to take a fresh Ubuntu server to a hardened, production-ready baseline — with a guided terminal UI,
a plan you approve before anything changes, and a `doctor` that checks the server against that baseline later.

```
server-forge — answer each question, Enter keeps the value in brackets
Profile: minimal · Components: base admin-user ufw ssh crowdsec unattended-upgrades audit

Plan
  base: apt upgrade, then install: curl wget git vim htop tree unzip jq ca-certificates gnupg chrony
  admin-user: create user alice (bash, group sudo, password from /etc/server-forge/secrets)
  ufw: allow: 22/tcp, 2222/tcp (the current SSH port stays open until ssh confirms the new one)
  ssh: write /etc/ssh/sshd_config.d/00-server-forge.conf: port 22 -> 2222, keys only, no root, only alice
  crowdsec: install crowdsec crowdsec-firewall-bouncer-nftables, collections linux and sshd
  unattended-upgrades: security origins only, reboot automatically at 04:00 when needed
  audit: install auditd and lynis; run lynis now and every month
Apply this plan? [Y/n]
```

The admin's shell (zsh, prompt, CLI tools) comes from the sister project
[server-shell](https://github.com/luispoliveira/server-shell), installed by the `server-shell` component.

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

It prints the admin's sudo password once (if it generated it): just before `server-shell` runs, because its `sudo`
asks for it, or else at the end. It is also in `/etc/server-forge/secrets` (root only).

## Headless (cloud-init, a second server)

Every answer is saved in `/etc/server-forge/answers.env`. Copy it to another server and run:

```sh
curl -fsSL https://raw.githubusercontent.com/luispoliveira/server-forge/main/tools/install.sh \
  | sh -s -- install --yes --config /root/answers.env
```

`--yes` skips the wizard and the confirmation; the login test is skipped too, so the SSH change relies on the other
guards (the admin has a key, the firewall allows the new port, `sshd -t` passes). `server-shell` is skipped
(`SKIP` in the plan and in the output): its packages need the admin's sudo password, so it is added later with
`server-forge install` on a terminal. Once installed, `update` keeps it current without questions. `node` needs
server-shell's Node, so it is skipped with it, and runs headless once server-shell is installed. `tailscale` joins
with the auth key in the environment (`SF_TAILSCALE_AUTHKEY=tskey-auth-… server-forge install --yes …`; never saved);
closing public SSH needs the login test, so `--yes` refuses `SF_TAILSCALE_CLOSE_SSH=yes` until it is closed.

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
| `SF_TAILSCALE_CLOSE_SSH` | `no` | `yes`/`no`: SSH only through the tailnet (see **Tailscale** below) |
| `SF_CROWDSEC_ALLOWLIST` | — | IPs/CIDRs CrowdSec must never ban, e.g. `203.0.113.7 198.51.100.0/24`; removing an entry removes it from the allowlist (in the wizard, `none` clears it) |
| `SF_UPGRADES_REBOOT` | `yes` | `yes`/`no`: reboot automatically when a security update needs it |
| `SF_UPGRADES_REBOOT_TIME` | `04:00` | time of that reboot (`HH:MM`, server timezone) |
| `SF_ZABBIX_SERVER` | — (required by `zabbix-agent`) | the Zabbix server's IP address: one IPv4 or IPv6, no range or name |
| `SF_ZABBIX_VERSION` | `7.0` | agent version, `7.0` or `8.0`; not newer than the Zabbix server. No downgrade: `uninstall zabbix-agent` first |
| `SF_ZABBIX_HOSTNAME` | `SF_HOSTNAME` (or the current hostname) | the host's name in Zabbix (`Hostname`) |
| `SF_ZABBIX_PSK` | `no` | `yes`/`no`: encrypt agent traffic with a pre-shared key |
| `SF_POSTGRES_DB` | — | application database and role (lower-case letters, digits, `_`); empty: none |
| `SF_BACKUP_HOST` | — (required by `backups`) | the storage box: host name or IP address |
| `SF_BACKUP_USER` | — (required by `backups`) | the storage box user |
| `SF_BACKUP_PORT` | `23` | the storage box's SSH port (SFTP) |
| `SF_BACKUP_REPO` | `server-forge/<hostname>` | the restic repository's path on the box (relative to the user's home) |
| `SF_BACKUP_PATHS` | — | extra absolute paths to back up, separated by spaces |

## Commands

```
server-forge install [--config FILE] [--yes]   wizard, plan, confirm, apply
server-forge plan    [--config FILE] [--yes]   show what install would change; changes nothing
server-forge doctor                            check every installed component (only FAIL exits ≠ 0)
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
| `tailscale` | adds Tailscale's apt repository (key checked by sha256), installs Tailscale and joins the tailnet as the server's hostname with an auth key (`SF_TAILSCALE_AUTHKEY`, or asked hidden; used once, never written anywhere). With `SF_TAILSCALE_CLOSE_SSH=yes`, closes public SSH after a login test over the tailnet. In no profile: pick it in the wizard or `SF_COMPONENTS` |
| `crowdsec` | adds CrowdSec's apt repository (key checked by sha256, no `curl | sh`), installs the engine and the nftables firewall bouncer, the `linux` and `sshd` collections, and the `server-forge` allowlist. No Console enrollment |
| `unattended-upgrades` | security updates only (release and ESM security origins), optional automatic reboot; its own apt drop-in, no mail |
| `audit` | auditd with a small rule set (identity files, sudoers, SSH config, server-forge, logins, time; keys `sf-*`); lynis at the end of the install and monthly |
| `docker` | adds Docker's apt repository (key checked by sha256), installs Docker Engine, Compose v2 and buildx, writes `/etc/docker/daemon.json` (ports on 127.0.0.1, `local` log driver), adds the admin to group `docker` |
| `nginx` | installs the distro's nginx, certbot and its nginx plugin (no certificate is requested); `server_tokens off`, TLSv1.2/1.3 only (commented out in `nginx.conf`, set in `conf.d/server-forge.conf`), rate-limit zones `general` (10r/s) and `api` (30r/s); the default site closes requests for unknown hosts (444); UFW 80/tcp and 443/tcp; with CrowdSec, the `nginx` collection and nginx's logs in its acquisition |
| `postgresql` | installs the distro's PostgreSQL (16 on 24.04, 18 on 26.04), listening on localhost only; memory settings from RAM in `conf.d/server-forge.conf` (`shared_buffers` 1/4, `effective_cache_size` 3/4, `maintenance_work_mem` 1/16 up to 2GB, `work_mem` 1/256 from 4MB); with `SF_POSTGRES_DB`, a role and a database of that name with a generated password |
| `redis` | installs the distro's Redis (7.0 on 24.04, 8.0 on 26.04), listening on localhost only, protected mode, a generated `requirepass`, `maxmemory` 1/10 of RAM (at least 64mb) with `allkeys-lru` (a cache: old keys are evicted when full), in `/etc/redis/server-forge.conf` included at the end of `redis.conf` |
| `zabbix-agent` | adds Zabbix's apt repository (key checked by sha256) and installs Zabbix agent 2 `SF_ZABBIX_VERSION`; sets `Server`, `ServerActive`, `Hostname` (and the TLS keys) in `zabbix_agent2.conf`; UFW 10050/tcp from `SF_ZABBIX_SERVER` only. In no profile: pick it in the wizard or `SF_COMPONENTS` |
| `server-shell` | runs server-shell's `install.sh` as the admin (`--profile server`; it may ask its own questions); `server-forge update` runs `server-shell update`, a second `install` leaves it alone. Only on a terminal |
| `node` | PM2 for the admin's Node apps, on top of the Node 26 that server-shell installs with mise (no second Node): `"npm:pm2" = "latest"` in the admin's `~/.config/mise/conf.d/server-forge.toml` (server-shell's `config.toml` is not touched), and `pm2-<admin>.service`, enabled at boot, running `pm2 resurrect` through mise's shims so Node and PM2 upgrades do not break it. Needs `server-shell`: selected with it, or installed before |
| `backups` | installs restic (Ubuntu's) and backs up, every night at 02:30 (up to 15 min later; a missed run happens after boot), those of `/etc /home /root /var/www /opt /var/backups` that exist plus `SF_BACKUP_PATHS`, to `sftp://SF_BACKUP_USER@SF_BACKUP_HOST:SF_BACKUP_PORT/SF_BACKUP_REPO`, with an SSH key of its own and a generated password. With PostgreSQL installed, `pg_dumpall` to `/var/backups/postgresql/all.sql` (0600) first; a failed dump fails the run. Keeps 7 daily, 4 weekly and 6 monthly snapshots, prunes on Sundays. In no profile: pick it in the wizard or `SF_COMPONENTS` |

| Profile | Components |
|---|---|
| `minimal` | `base admin-user ufw ssh crowdsec unattended-upgrades audit` |
| `web` | minimal + `nginx server-shell node` |
| `docker-host` | minimal + `docker nginx server-shell` |
| `db` | minimal + `postgresql redis server-shell` |

Components always run in the order of the table above. `doctor` also prints `SKIP` (not possible here, e.g. auditd in a container), `WARN`
(e.g. reboot required, lynis report older than 40 days) and `INFO` (the lynis hardening index and its age).

**Banned yourself?** From the provider's console: `cscli decisions delete --ip <your ip>`, then add it to
`SF_CROWDSEC_ALLOWLIST` and run `server-forge install` again. `ausearch -k sf-sshd` shows who changed the SSH config.

**Tailscale.** Create an auth key in the Tailscale admin console (*Settings → Keys*); it is needed only for the first
join. OpenSSH stays the SSH server (no Tailscale SSH). With `SF_TAILSCALE_CLOSE_SSH=yes` the install allows
`SF_SSH_PORT/tcp` on `tailscale0`, asks you to log in with `ssh -p PORT admin@<tailnet IP>` from a new terminal, and
only then deletes the public rule; from then on `ufw`, `ssh`, `install` and `update` keep SSH on the tailnet only, and
`doctor` fails if a public SSH rule appears. Changing `SF_SSH_PORT` keeps it on the tailnet. Closing needs the `ufw`
component. If the tailnet is unreachable (node key expired, logged out, tailscaled down), SSH is too: use the
provider's console, set `SF_TAILSCALE_CLOSE_SSH=no` in `/etc/server-forge/answers.env` and run
`server-forge install --yes`; it reopens public SSH first and needs no auth key. Disable key expiry for the server
in the admin console to avoid this. CrowdSec can ban tailnet
addresses after failed logins like any other; add `100.64.0.0/10` to `SF_CROWDSEC_ALLOWLIST` to prevent that.

**Docker ports.** Docker writes its own firewall rules, so UFW does not stop a published port. `daemon.json` makes
`-p 8080:80` and Compose `ports: ["8080:80"]` listen on 127.0.0.1 only: put NGINX in front. To publish to the world
on purpose, give the address: `-p 0.0.0.0:8080:80`. Swarm services ignore this setting. Members of group `docker`
can get root without a password. The install stops before any change when `/etc/docker/daemon.json` already has other
settings or when the distro's Docker packages (`docker.io`, `docker-compose-v2`, `containerd`, `runc`, …) are installed:
move the file away or `apt-get purge` them first (`/var/lib/docker` is kept).

**Security headers.** nginx's `add_header` at `http` level is dropped in any `server`/`location` that has its own
`add_header`, so the headers are a snippet: add `include snippets/server-forge-headers.conf;` to each `server` block
(and to each `location` with its own `add_header`). It sends `X-Frame-Options: SAMEORIGIN`, `X-Content-Type-Options`,
`Referrer-Policy`, `Permissions-Policy` and `Strict-Transport-Security` with `includeSubDomains; preload`: every
subdomain of that site must then be on HTTPS too. Certificates: `certbot --nginx -d example.com` once a site exists.

**Zabbix PSK.** With `SF_ZABBIX_PSK=yes`, the install that generates the key prints its identity
(`PSK-<SF_ZABBIX_HOSTNAME>`) and the key once; the key stays in `/etc/server-forge/secrets` as `ZABBIX_PSK` (kept when PSK is turned off, deleted by
`uninstall zabbix-agent`). In
Zabbix, on the host: *Encryption* → *Connections to host* PSK, *Connections from host* PSK only, then the same
identity and key. With `no`, agent traffic is not encrypted. Register the host in Zabbix yourself, with the same
host name.

**PostgreSQL.** The install that creates `SF_POSTGRES_DB` prints its URL once,
`postgresql://<db>:<password>@127.0.0.1:5432/<db>`; the password stays in `/etc/server-forge/secrets` as
`POSTGRES_<DB>_PASSWORD`. Changing `SF_POSTGRES_DB` adds the new database and keeps the old one. A role that already
exists without that secret stops the install (its password is never reset). To change a memory setting, put it in a
later file of the same directory, e.g. `/etc/postgresql/16/main/conf.d/zz-local.conf`, and restart PostgreSQL.
**Redis.** The install that generates the password prints it once; it stays in `/etc/server-forge/secrets` as
`REDIS_PASSWORD`. Connect with `REDISCLI_AUTH=<password> redis-cli` or `redis://:<password>@127.0.0.1:6379`.

PostgreSQL and Redis listen on 127.0.0.1 only, which Docker containers cannot reach: run the app on the host or
the database in Compose.

**Node apps (PM2).** Start an app as the admin (`pm2 start app.js --name app`), then `pm2 save`: at boot,
`pm2-<admin>.service` brings back the saved list. An app that was not saved does not come back. `doctor` checks that
the unit is enabled and active and that `pm2 ping` answers. When `install` or `update` brings a new PM2, it runs `pm2 save`
and restarts the unit (as `pm2 update` does), so the running apps come back on the new PM2.

**Backups.** The install that generates the key prints its public key: add it to the box (on a Hetzner storage box,
`~/.ssh/authorized_keys` of `SF_BACKUP_USER`, with SSH support on). On a terminal the install waits for you to confirm
and creates the repository; with `--yes`, or when the box cannot be reached, it warns and the first nightly run creates
it. The install that generates the repository password prints it once (also in `/etc/server-forge/secrets` as
`BACKUP_PASSWORD`): **keep a copy off this server** (a password manager): the secrets file is in the backup itself, and
without the password no backup can be read. `doctor` fails when the latest snapshot is older than 48 hours or there is
none. Docker volumes (`/var/lib/docker`) are not backed up; add their paths to `SF_BACKUP_PATHS` or dump them to
`/var/backups` yourself. Run a backup now with `server-forge-backup`; any restic command on the repository with
`server-forge-backup restic …`, e.g. `server-forge-backup restic snapshots`. To restore on any machine with restic, the
key and the password:

```sh
export RESTIC_PASSWORD_COMMAND="sed -n 's/^BACKUP_PASSWORD=//p' /etc/server-forge/secrets"  # or RESTIC_PASSWORD=…
restic -r sftp://USER@HOST:23/server-forge/HOSTNAME \
  -o sftp.args='-i /root/.ssh/server-forge-backup -o IdentitiesOnly=yes -o UserKnownHostsFile=/root/.ssh/server-forge-backup.known_hosts' \
  restore latest --target /var/tmp/restore --include /srv/data
```

The PostgreSQL dump restores with `psql -f all.sql` as `postgres`.

`uninstall` never removes `base`, `admin-user`, `ufw` or `ssh`: undoing them would reopen the server.
`uninstall crowdsec` purges CrowdSec and its repository (UFW stays as it is); `unattended-upgrades` removes only
server-forge's drop-in (Ubuntu's default security updates continue); `audit` removes auditd and lynis but keeps logs
and reports; `docker` purges the packages and removes its repository and `daemon.json` but keeps `/var/lib/docker` (images,
volumes); `nginx` removes (not purges) the packages and server-forge's nginx files, keeping your sites and
`/etc/letsencrypt`, and closes 80/443 unless they are in `SF_UFW_ALLOW`; `zabbix-agent` purges the agent and removes
its repository, key, PSK (file and secret) and firewall rule; `postgresql` removes (not purges) the packages and its
`conf.d` file, keeping `/var/lib/postgresql`, the roles and their secrets; `redis` removes the package, its config file and include line, and `REDIS_PASSWORD`; `server-shell` runs `server-shell uninstall` as the admin (dotfiles back, system packages stay); `node` stops and
removes `pm2-<admin>.service` (the apps stop with it) and server-forge's mise `conf.d` file, leaving server-shell, mise
and Node; PM2 stays in mise's installs until the admin runs `mise prune`; `backups` removes the timer, its service and
`server-forge-backup`, and keeps the key, `BACKUP_PASSWORD` and the repository on the box; `tailscale` refuses while
public SSH is closed (set `SF_TAILSCALE_CLOSE_SSH=no` and run `install` first; `uninstall` without a name stops there
too, before the components after it), otherwise logs the node out of the tailnet and purges the package, its
repository and key.

## What it writes

- `/opt/server-forge` (the clone) and `/usr/local/sbin/server-forge`
- `/etc/server-forge/answers.env` and `/etc/server-forge/secrets` (both 0600)
- `/var/lib/server-forge/state` (installed components, firewall rules it added, `ssh-private` while public SSH is
  closed by `tailscale`)
- `/var/log/server-forge.log` (full output of every apply, 0600)
- `/etc/apt/sources.list.d/crowdsec.sources`, `/etc/apt/preferences.d/crowdsec`, `/etc/apt/keyrings/crowdsec.asc`
  and the nftables tables `crowdsec`/`crowdsec6` (next to UFW's)
- `/etc/apt/sources.list.d/tailscale.sources`, `/etc/apt/keyrings/tailscale.gpg`
- `/etc/apt/apt.conf.d/52server-forge-upgrades`
- `/etc/apt/sources.list.d/docker.sources`, `/etc/apt/keyrings/docker.asc`, `/etc/docker/daemon.json`
- `/etc/nginx/conf.d/server-forge.conf`, `/etc/nginx/snippets/server-forge-headers.conf`,
  `/etc/nginx/sites-available/server-forge-default` (enabled in place of `default`), the `server_tokens`/`ssl_protocols`
  lines of `nginx.conf` commented out, `/etc/crowdsec/acquis.d/server-forge-nginx.yaml` (unless CrowdSec already reads
  nginx's logs)
- `/etc/apt/sources.list.d/zabbix.sources`, `/etc/apt/preferences.d/zabbix`, `/etc/apt/keyrings/zabbix.gpg`,
  `/etc/zabbix/zabbix_agent2.conf` (keys at its end, after `# server-forge`), `/etc/zabbix/server-forge.psk`
- `/etc/postgresql/<version>/main/conf.d/server-forge.conf`
- `/etc/systemd/system/pm2-<admin>.service` and the admin's `~/.config/mise/conf.d/server-forge.toml`
- `/usr/local/sbin/server-forge-backup` (0700), `server-forge-backup.service` and `.timer`,
  `/root/.ssh/server-forge-backup` (and `.pub`, `.known_hosts`; root's own `~/.ssh/config` and `known_hosts` are not
  touched), `/var/backups/postgresql/all.sql`
- `/etc/redis/server-forge.conf` (0640) and its `include` line at the end of `/etc/redis/redis.conf`
- `/etc/audit/rules.d/50-server-forge.rules`, `server-forge-lynis.service` and `.timer` (the distro's daily
  `lynis.timer` is disabled)
- the system changes listed per component above

## Development

See [CLAUDE.md](CLAUDE.md). Short version: `tests/run.sh` (Docker, network) and `BASE=ubuntu:26.04 tests/run.sh`.

## License

MIT
