# Design

## Context

See proposal.md (Why). The engine already gives each component `defaults_/ask_/validate_/plan_/apply_/doctor_` and an
optional `uninstall_`, runs `apply_*` in a subshell with output to the log, and keeps `component <name>` in the
state. `doctor_check` prints PASS/FAIL; `base` already prints a SKIP line by hand. Tests run in a privileged
systemd container on 24.04 and 26.04, where the kernel audit system is not usable.

Facts checked on 2026-12-16:
- Ubuntu's archive has `crowdsec` 1.4.6 and the iptables bouncer 0.0.25 on both releases, and no nftables bouncer.
- `packagecloud.io/crowdsec/crowdsec/ubuntu` serves `noble` (crowdsec 1.8.3, `crowdsec-firewall-bouncer-nftables`)
  but has no `resolute` dist (404).
- CrowdSec recommends LAPI AllowLists (`cscli allowlists`, since 1.6.8) for IP/CIDR allowlisting.
- Distro lynis: 3.0.9 (24.04), 3.1.6 (26.04). auditd: 3.1.2 and 4.1.2.

## Goals / Non-Goals

**Goals:**
- Three independent components that follow the existing component contract, with no new runtime dependency.
- Each one installs, re-runs idempotently, checks itself in `doctor` and uninstalls cleanly.

**Non-Goals:**
- The `crowdsecurity/nginx` and `base-http-scenarios` collections. The phase-3 `nginx` component installs them when
  `crowdsec` is in the state.
- CrowdSec Console enrollment, notifications and email of any kind. Alerts go through Zabbix in phase 3.
- Fixing lynis findings automatically. The index is shown, not acted on.

## Decisions

### Run order and protection
`ORDER=(base admin-user ufw ssh crowdsec unattended-upgrades audit)`. The new components are not added to `PROTECTED`.
`crowdsec` runs after `ssh` so the SSH port and logs are final before the sshd collection starts watching. `audit`
runs last so lynis scores the finished server. All three use `PROFILES="minimal web docker-host db"`.

### CrowdSec apt source with a pinned key
`apply_crowdsec` downloads `https://packagecloud.io/crowdsec/crowdsec/gpgkey` to a temp file and compares its sha256
with `CROWDSEC_KEY_SHA256` in `components/crowdsec.sh`. On a mismatch it dies before writing anything. On a match it
stores the key armoured as `/etc/apt/keyrings/crowdsec.asc` (apt reads it, so no gpg is needed) and writes `/etc/apt/sources.list.d/crowdsec.sources` (deb822,
`Signed-By:` that keyring) and pins the repository in `/etc/apt/preferences.d/crowdsec` so only the two CrowdSec packages come from it. Then `apt-get update` and
`apt_get install crowdsec crowdsec-firewall-bouncer-nftables`.

- **Suite:** packagecloud has no `resolute` dist, so `Suites: noble` on both releases. The packages are static Go
  binaries with no 24.04-only library dependencies. When packagecloud publishes `resolute`, it becomes one line
  (suite from `VERSION_CODENAME`).
- **Alternatives:** the distro 1.4.6 (old, no nftables bouncer) and `install.crowdsec.net | sh` (breaks the
  pinned-download rule) were rejected with the owner.
- The file is written with a compare-then-write helper, so a second run changes nothing.

### Bouncer next to UFW
UFW 0.36 on 24.04/26.04 uses the nftables backend. The nftables bouncer creates its own `crowdsec`/`crowdsec6` tables
with a drop chain and a high-priority hook. That is independent of UFW's tables, so UFW rules and `ufw-rule` state
are untouched. The package registers the bouncer with the local API on install, so no API key handling is needed in
server-forge.

### Collections
When a collection is missing: `cscli hub update`, `cscli collections install`, then `systemctl reload crowdsec` (or
`restart`). Nothing is downloaded when both are present (the package setup already installs them on a server with sshd). sshd logs come from journald on 24.04+. The
`linux` collection's acquisition covers it, and the port change does not matter to the parser.

### Allowlist via cscli allowlists
One LAPI allowlist named `server-forge`. Apply: create it if missing, add every entry of `SF_CROWDSEC_ALLOWLIST` that
is not in it, and remove entries that are in it but not in the answers (the sync the spec asks for). Other allowlists
are never read or written. This is chosen over a parser whitelist file because CrowdSec recommends it for IP/CIDR and
it also filters community blocklist pulls. `validate_crowdsec` checks every entry as an IPv4 or IPv6 address,
optionally with `/prefix`. This is a small regex validator in `lib/common.sh`, `valid_ip_or_cidr`, next to
`valid_port`.

### unattended-upgrades drop-in
`/etc/apt/apt.conf.d/52server-forge-upgrades`. It sorts after `20auto-upgrades` and `50unattended-upgrades`, so its
values win. Content:
- `APT::Periodic::Update-Package-Lists "1"; APT::Periodic::Unattended-Upgrade "1";`
- `#clear Unattended-Upgrade::Allowed-Origins;` then `${distro_id}:${distro_codename}-security`,
  `${distro_id}ESMApps:${distro_codename}-apps-security`, `${distro_id}ESM:${distro_codename}-infra-security`.
  `#clear` drops the plain release pocket that Ubuntu's `50unattended-upgrades` adds, so the list is security only.
- `Unattended-Upgrade::Automatic-Reboot "true|false"; Unattended-Upgrade::Automatic-Reboot-Time "HH:MM";`
- `#clear Unattended-Upgrade::Mail;`

`50unattended-upgrades` is never edited, so package upgrades never prompt about a changed conffile. Validation:
`SF_UPGRADES_REBOOT` is `yes|no`, and `SF_UPGRADES_REBOOT_TIME` matches `^([01][0-9]|2[0-3]):[0-5][0-9]$`. The wizard asks
the reboot as a `yes/no` `ui_input` (so Enter keeps the saved value) and asks the time only when reboot is `yes`.

### audit: rules file and lynis units
- `components/audit.rules` (in repo) is copied to `/etc/audit/rules.d/50-server-forge.rules`, then `augenrules --load`.
  `augenrules --load` fails when the kernel refuses any rule, so its exit status is not trusted: apply then checks
  that every `sf-` key is in `auditctl -l` and dies naming the missing one. The `b32` line is last for that reason.
  The rules are `-w <path> -p wa -k sf-<topic>` for identity, sudoers, sshd, server-forge, logins (`/var/log/wtmp`,
  `/var/log/btmp`, `/var/log/lastlog`), and `-a always,exit -F arch=b64 -S adjtimex,settimeofday,clock_settime -k
  sf-time` (plus a `b32` line). There is no `-e 2`: immutable rules would need a reboot to change, and
  `update` must be able to reload them.
- In a container `augenrules --load` fails. `apply_audit` installs the file and runs the load only when
  `systemd-detect-virt --container` says no container (`|| true` on the detection).
- lynis: `lynis audit system --cronjob --quiet` at the end of `apply_audit`, which writes `/var/log/lynis-report.dat`.
  Units `server-forge-lynis.service` (oneshot, same command) and `server-forge-lynis.timer` (`OnCalendar=monthly`,
  `Persistent=true`, `RandomizedDelaySec=1h`) are written from heredocs in the component, then `daemon-reload` and
  `enable --now` the timer. The names are prefixed so they never clash with the distro's units. The distro `lynis`
  package ships its own **daily** `lynis.timer`, enabled; apply disables it, or lynis would run every day.
- Re-running apply runs lynis again. That is accepted: `update` refreshes the index, and the report is not a file
  that idempotence compares.

### doctor WARN and INFO
`ui_line` already accepts any label. WARN is printed yellow and INFO dim, like SKIP. New helpers in `lib/common.sh`
are `doctor_warn TEXT` and `doctor_info TEXT`. They print the line and never touch `DOCTOR_FAILS`. A container check
`in_container` (`systemd-detect-virt --container -q`) is shared by `audit`'s doctor.
- `unattended-upgrades`: PASS/FAIL for the drop-in and for `apt-daily.timer`/`apt-daily-upgrade.timer` enabled. WARN
  `reboot required (<packages>)` when `/var/run/reboot-required` exists, with packages from `.pkgs`.
- `audit`: auditd active and `auditctl -l | grep -q sf-` give PASS/FAIL, or SKIP in a container. Timer enabled gives
  PASS/FAIL. INFO `lynis hardening index N (report D days old)`. WARN when the report is missing or D > 40.
- `crowdsec`: `crowdsec` active, `crowdsec-firewall-bouncer` active, `cscli bouncers list -o raw` has a row, and
  `cscli collections list -o raw` contains `crowdsecurity/sshd`.

### Uninstall
- `crowdsec`: `apt-get purge -y crowdsec crowdsec-firewall-bouncer-nftables`. The bouncer's purge deletes its
  nftables tables; `nft delete table` runs after it, guarded by `|| true` for leftovers. Then it removes the source and
  keyring and runs `apt-get update`.
- `unattended-upgrades`: removes the drop-in only.
- `audit`: disables and removes the units, removes the rules file, and runs `apt-get remove -y auditd lynis` (not
  purge, so `/var/log/audit` and the lynis reports stay).

`cmd_uninstall` runs each `uninstall_*` through the same logged subshell as `apply_*` (`run_logged`), so a failure
prints FAIL and the output's tail instead of ending silently.

### Tests
- `tests/test_protection.sh` is new. It runs a headless install with `SF_COMPONENTS="base admin-user ufw ssh crowdsec
  unattended-upgrades audit"` and allowlist entries, and checks each spec scenario that is testable in a container:
  packages and source, collections, allowlist add/remove sync, `apt-config dump` values, `unattended-upgrade --dry-run`,
  rules file identical, lynis report and timer, doctor PASS/WARN/INFO/SKIP lines, second-run idempotence (checksums of
  the drop-in, the sources file, the rules file and the units), validation refusals (bad allowlist, bad time, bad
  yes/no), and each uninstall.
- The key-mismatch scenario is tested by running `apply_crowdsec` with `CROWDSEC_KEY_SHA256` overridden. The variable
  is assigned with `: "${CROWDSEC_KEY_SHA256:=…}"` so a test can set it, which no answer key can.
- `test_apply.sh` and `test_cli.sh` keep testing `minimal`, which now includes the three components. Their
  expectations about the selection and `list` are updated. `test_wizard.sh` gets the new answers (allowlist, reboot,
  time) in its pty script.

## Risks / Trade-offs

- [packagecloud rotates its key] → the sha256 check fails loudly on install. The fix is one line in
  `components/crowdsec.sh`. `doctor` is unaffected on existing servers.
- [The noble suite on 26.04 could one day ship a package that needs 24.04-only libraries] → the install would fail
  at apt, not silently. Switch the suite to `resolute` once it exists. Checked again before each release.
- [nftables bouncer inside the privileged test container touches the CI host's netfilter] → tables are named
  `crowdsec*` and the container is thrown away. Acceptable for CI, and the same exposure UFW already has.
- [auditd untested at runtime in CI] → SKIP in the container, and the pre-release VM run (already in the roadmap
  risks) covers rule loading.
- [lynis adds ~1–2 min to every install and update] → accepted by the owner so `doctor` always has a fresh index.
- [Automatic reboot at 04:00 interrupts running work] → owner's choice, and `SF_UPGRADES_REBOOT=no` turns it off.
  `doctor` then WARNs on a pending reboot.
- [The crowdsec sshd scenario bans the owner after failed logins] → `SF_CROWDSEC_ALLOWLIST`. Recovery from the
  provider console: `cscli decisions delete --ip <ip>`, documented in the README.

## Migration Plan

Servers installed with phase 1 get the new components only when asked. `update` applies only the components in the
state. To add them: `server-forge install` with the `minimal` profile (the wizard asks the new questions), or
`SF_COMPONENTS` with the new names. Rollback is `server-forge uninstall <component>`.
