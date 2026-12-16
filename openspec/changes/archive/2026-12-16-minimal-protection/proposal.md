# Proposal

## Why

Phase 1 left `minimal` with a firewall and a hardened SSH, but nothing bans brute-force sources, applies security
patches on its own, or records and scores what happens on the server. The 2026 guide did all three by hand
(CrowdSec, unattended-upgrades, auditd + lynis); this change turns them into components so `minimal` matches the
guide (roadmap phase 2) and fixes what no longer holds in 2027. Ubuntu's crowdsec is stuck at 1.4.6 and has no
nftables bouncer. The guide installed it with `curl | sh` and sent mail.

## What Changes

- New component `crowdsec`: CrowdSec and its nftables firewall bouncer from CrowdSec's official apt repository.
  The source file is written by server-forge and the repository key is checked against a sha256 in this repo, with
  no `curl | sh`. Installs the `crowdsecurity/linux` and `crowdsecurity/sshd` collections. New answer key
  `SF_CROWDSEC_ALLOWLIST` is an optional list of IPs/CIDRs that are never banned. There is no Console enrollment.
- New component `unattended-upgrades`: our own apt drop-in that upgrades security origins only and reboots
  automatically when needed at a set time. New answer keys `SF_UPGRADES_REBOOT` (default `yes`) and
  `SF_UPGRADES_REBOOT_TIME` (default `04:00`). No mail.
- New component `audit`: auditd with a small rule set kept in this repo, and lynis run once at the end of the apply
  and then monthly by a systemd timer. `doctor` shows the last hardening index and its age.
- All three join every profile (`minimal web docker-host db`). They run after `ssh` and are not protected, so
  `uninstall` may remove them.
- `doctor` gains non-failing `WARN` and `INFO` lines, for example "reboot required" and the hardening index. Only
  `FAIL` makes it exit ≠ 0.

## Capabilities

### New Capabilities
- `intrusion-prevention`: banning hostile sources from their logs: CrowdSec engine, firewall bouncer, collections,
  allowlist, and their doctor checks.
- `auto-updates`: unattended security upgrades and automatic reboots, and their doctor checks.
- `auditing`: system audit records (auditd rules) and the periodic hardening audit (lynis), and their doctor checks.

### Modified Capabilities
- `cli`: the profile/order requirement now lists the new components in the fixed run order and in the `minimal`
  selection; the `doctor` requirement allows non-failing `WARN`/`INFO`/`SKIP` lines.

## Open questions

None open. Decided with the owner (2026-12-16): official CrowdSec repo with a pinned key; optional allowlist, no
Console enrollment; reboot on at 04:00; security origins only; small in-repo audit rule set; lynis on apply and
monthly. The `crowdsecurity/nginx` collection is installed by the phase-3 `nginx` component when `crowdsec` is
present. It is out of scope here.

## Impact

- New files `components/crowdsec.sh`, `components/unattended-upgrades.sh` and `components/audit.sh`. The CrowdSec
  repository key's sha256 and the audit rules live in the repo.
- `bin/server-forge`: `ORDER` grows. `lib/ui.sh` and `lib/common.sh` get the `WARN`/`INFO` doctor lines.
- On the server: a new apt source (`packagecloud.io/crowdsec`) and key, nftables rules from the bouncer next to UFW,
  `/etc/apt/apt.conf.d` drop-in, `/etc/audit/rules.d` file, a lynis systemd service and timer.
- Tests: new test file(s) in `tests/`. auditd cannot run in the test container, so its runtime is covered by a
  `SKIP` there and by the pre-release VM run.
- `README.md` (components, answer keys, what changes on the server) and `docs/ROADMAP.md` (phase 2 items).
