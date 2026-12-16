# Design

## Context

See proposal.md - Why. Components follow `components/crowdsec.sh` (pinned repository key, `put_file`, metadata
lines). `web-monitoring` is a second change that lands after this one.

## Goals / Non-Goals

**Goals:** `docker` and `server-shell` as ordinary components (plan, apply, doctor, uninstall, idempotent).

**Non-Goals:** `nginx` and `zabbix-agent` (change `web-monitoring`); changes to the server-shell repository; rootless
Docker; `ufw-docker`.

## Decisions

- **Both binding settings.** `"ip": "127.0.0.1"` covers only the default bridge; Compose creates user-defined
  networks, which need `default-network-opts`. `daemon.json`:
  `{"ip":"127.0.0.1","default-network-opts":{"bridge":{"com.docker.network.bridge.host_binding_ipv4":"127.0.0.1"}},"log-driver":"local"}`.
  `local` rotates logs by itself. An explicit `0.0.0.0:80:80` still publishes to the world: that is a choice the
  user makes. Swarm services ignore both settings.
- **Never overwrite foreign setup.** A different `daemon.json`, or distro packages that conflict with the official
  ones, stop the run in `validate_docker` (before any change) with what to move or remove.
- **server-shell only on a terminal** (owner). Its apt packages need the admin's `sudo` password. No `NOPASSWD`, no
  pre-installing its packages here. First install: `runuser --pty -l <admin>` running its `install.sh --profile server`
  (without `--yes`, so it also asks its own questions). Once in the state, only `server-forge update` runs
  `server-shell update` (normally no sudo); a second `install` leaves it alone, because `server-shell update` pulls
  upstream and `install` must change no file. `--pty` because `runuser -c` starts a new session without a terminal,
  where sudo cannot ask (found with the real installer; it also keeps the admin off root's terminal).
  `SF_SERVER_SHELL_URL` (not an answer key) overrides the script URL for tests.
- **Skip is a function**, `skip_<component>`: it prints a reason and returns 0 to skip. `apply_components` then
  prints `SKIP`, runs nothing and records nothing; `plan` shows the reason. Chosen over a special exit code from
  `apply_*`, which would fight the ERR trap.
- **Order:** `... audit docker server-shell`. server-shell is last so a wrong password blocks nothing else; the next
  change puts `nginx zabbix-agent` before it.
- **Uninstall.** `docker`: purge the packages (as `crowdsec` does), repository, key and `daemon.json`; keep `/var/lib/docker`.
  `server-shell`: run `server-shell uninstall` as the admin. `cmd_uninstall` must load the saved answers first
  (it does not today) to know the admin user.

## Risks / Trade-offs

- `dockerd` inside the test container fails on overlay-on-overlay → `tests/run.sh` mounts `/var/lib/docker` and
  `/var/lib/containerd` (Docker 29 uses containerd's snapshotter) as anonymous volumes. The ubuntu images' `policy-rc.d`
  stops apt from starting services, so `apply_docker` runs `systemctl enable --now docker` itself.
- `--yes` installs never get the shell → accepted by the owner; the `SKIP` line says how to get it.
- server-shell is fetched unpinned from its `master` → same owner; it cannot carry a sha256 here without breaking
  its own `update`.
- `docker` group is root-equivalent → roadmap decision; stated in the plan and README.
