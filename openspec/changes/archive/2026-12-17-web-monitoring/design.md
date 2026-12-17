# Design

## Context

See proposal.md - Why. Apply after `docker-host`. Checked on 2026-12-16:
- 26.04's `nginx.conf` sets `server_tokens build;`; a `conf.d` file setting it again fails `nginx -t` with
  "directive is duplicate". 24.04's enables TLS 1.0 and 1.1.
- `repo.zabbix.com` has `zabbix-agent2` for noble and resolute under `zabbix/7.0/ubuntu` and
  `zabbix/8.0/stable/ubuntu`.

## Goals / Non-Goals

**Goals:** a hardened, empty web server; an agent the Zabbix server can read.

**Non-Goals:** sites, certificates and a `site add` command (phase 5); agent plugins; registering the host in Zabbix.

## Decisions

- **nginx.conf is edited.** Comment out its `server_tokens` and `ssl_protocols` lines (idempotent) and set both in
  `conf.d/server-forge.conf`, together with the rate-limit zones `general` (10r/s) and `api` (30r/s).
- **Headers as a snippet**, `snippets/server-forge-headers.conf`, for site files to include: `add_header` at http
  level is silently dropped by any `add_header` in a server or location. Values from the 2026 guide.
- **Default site** replaced: port 80 answers 444 to unknown hosts. No 443 listener until there is a certificate.
- **UFW.** `nginx` adds 80/tcp and 443/tcp, recorded as `ufw-rule` only when added; uninstall deletes the recorded
  ones not listed in `SF_UFW_ALLOW`. `zabbix-agent` records the full rule
  (`from <ip> to any port 10050 proto tcp`) and deletes recorded 10050 rules that no longer match. No new state
  format. Without UFW installed, no rule is added.
- **CrowdSec:** when `cscli` exists, install `crowdsecurity/nginx` and write
  `/etc/crowdsec/acquis.d/server-forge-nginx.yaml` (nginx logs did not exist when CrowdSec was installed).
- **Remove, not purge,** nginx on uninstall, so sites in `/etc/nginx` and `/etc/letsencrypt` stay.
- **Zabbix repository** written by server-forge with a pinned key (compute the sha256 during implementation), not
  the `zabbix-release` package. Only `zabbix-agent2` is installed.
- **7.0 on arm64** comes from `zabbix/7.0/ubuntu-arm64`: the 7.0 `ubuntu` tree has no arm64 (8.0 has every
  architecture in `stable/ubuntu`).
- **apt pin** `/etc/apt/preferences.d/zabbix`: `zabbix-agent2` at 990 from `repo.zabbix.com` and -1 from Ubuntu, so
  universe's agent is never installed in its place (it was, on 26.04 arm64, before the pin).
- **Config:** set `Server`, `ServerActive`, `Hostname` and the TLS keys in `zabbix_agent2.conf`. A drop-in would
  repeat keys the main file sets; whether agent 2 accepts that is unverified.
- **`SF_ZABBIX_SERVER` is one IP** (no CIDR, no name): the firewall needs an address and `ServerActive` rejects CIDR.
- **PSK optional, off** (owner). Identity `PSK-<SF_ZABBIX_HOSTNAME>`, 64 hex chars, kept as `ZABBIX_PSK` in the
  secrets file; identity and key shown once, to paste into the Zabbix server. Turning PSK off keeps the key (turning
  it on again reuses it); `uninstall zabbix-agent` deletes it, so a reinstall shows a new one.
- **Doctor checks UFW only when UFW is installed**, as rules are only added then.
- **No downgrade:** 8.0 installed and 7.0 answered stops in validation.

## Risks / Trade-offs

- PSK off by default → metrics in clear text; the plan says so.
- HSTS `includeSubDomains; preload` from the guide affects every subdomain of a site that includes the snippet →
  stated in the README.
- CrowdSec added after nginx may detect the logs itself and read them twice → check with `cscli` in the tests
  (3 requests must make CrowdSec read 3 lines).
- An agent newer than the Zabbix server does not work → the wizard question says so.
