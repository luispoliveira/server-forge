# Tasks

## 1. Engine: order and doctor WARN/INFO (cli)

- [x] 1.1 Tests first: in `tests/test_cli.sh` expect `Components: base admin-user ufw ssh crowdsec unattended-upgrades audit` for `minimal`, add the "Protection runs after access" order case (`SF_COMPONENTS="audit crowdsec ssh"` → `ssh crowdsec audit`), and add a doctor case where only WARN/INFO lines besides PASS give exit 0. In `tests/test_wizard.sh` update the expected `Components:` line. Run `tests/run.sh tests/test_cli.sh` and confirm the new cases fail
- [x] 1.2 Add `doctor_warn`, `doctor_info` and `in_container` to `lib/common.sh` and the WARN (yellow) and INFO (dim) colours to `ui_line` in `lib/ui.sh`. Extend `ORDER` in `bin/server-forge` with `crowdsec unattended-upgrades audit` (not `PROTECTED`). Create the three component files with metadata and empty stubs so sourcing works. Verify `tests/run.sh tests/test_cli.sh` passes and shellcheck is clean

## 2. unattended-upgrades (auto-updates)

- [x] 2.1 Tests first: create `tests/test_protection.sh` with the auto-updates scenarios: validation refusals (`SF_UPGRADES_REBOOT=maybe`, `SF_UPGRADES_REBOOT_TIME=25:00`), defaults in `apt-config dump` (reboot true, 04:00, only security origins, no Mail, Periodic 1), `SF_UPGRADES_REBOOT=no` → `"false"`, `unattended-upgrade --dry-run` exits 0, drop-in checksum unchanged on a second run, doctor WARN on `/var/run/reboot-required` with exit 0, doctor FAIL when the drop-in is deleted, and uninstall removing only the drop-in. Run it and confirm the cases fail
- [x] 2.2 Implement `components/unattended-upgrades.sh` (keys `SF_UPGRADES_REBOOT SF_UPGRADES_REBOOT_TIME`, defaults, wizard with time asked only when reboot is yes, validation, plan, apply writing `/etc/apt/apt.conf.d/52server-forge-upgrades` only when the content differs, doctor, uninstall) as in design.md. Verify `tests/run.sh tests/test_protection.sh` passes the auto-updates cases on 24.04 and 26.04

## 3. crowdsec (intrusion-prevention)

- [x] 3.1 Download the packagecloud key, review its fingerprint (`gpg --show-keys`), and record its sha256 as `CROWDSEC_KEY_SHA256` (overridable with `:=`) in `components/crowdsec.sh` with a comment naming the fingerprint. Verify by recomputing the sha256 of a fresh download
- [x] 3.2 Tests first: add the intrusion-prevention scenarios to `tests/test_protection.sh`: invalid allowlist entry refused at validation with nothing installed, packages installed with `apt-cache policy crowdsec` from packagecloud, exactly one CrowdSec source, collections linux and sshd enabled, both services active, allowlist contains the entries and `203.0.113.7` is reported allowlisted, entry removed on re-run with a shorter list, no Console enrollment, second-run checksums unchanged, key mismatch (overridden sha256) leaves no source and no package, doctor FAIL when the bouncer is stopped, and uninstall purging packages and source with `ufw status` unchanged. Add `valid_ip_or_cidr` cases to the validation checks. Run and confirm they fail
- [x] 3.3 Implement `valid_ip_or_cidr` in `lib/common.sh` and `components/crowdsec.sh` (key `SF_CROWDSEC_ALLOWLIST`, wizard input, validation, plan, apply: key check, deb822 source on suite `noble`, install, hub collections, `server-forge` allowlist sync, service start; doctor; uninstall) as in design.md. Verify `tests/run.sh tests/test_protection.sh` passes the intrusion-prevention cases on 24.04 and 26.04

## 4. audit (auditing)

- [x] 4.1 Tests first: add the auditing scenarios to `tests/test_protection.sh`: `auditd` and `lynis` installed, `/etc/audit/rules.d/50-server-forge.rules` byte-identical to `components/audit.rules`, every rule key starts with `sf-` and covers the paths in the spec, `/var/log/lynis-report.dat` has `hardening_index=` 0–100, timer enabled with a next run, units and rules file unchanged on a second run, doctor SKIP for auditd in the container, INFO line with the index and age, WARN when the report is older than 40 days (`touch -d`), FAIL when the timer is disabled, and uninstall leaving `/var/log/lynis-report.dat` with auditd no longer `installed`. Run and confirm they fail
- [x] 4.2 Write `components/audit.rules` and implement `components/audit.sh` (no keys; plan, apply with the rules copy, `augenrules --load` outside containers, the lynis run and the `server-forge-lynis` service and timer, doctor, uninstall) as in design.md. Verify `tests/run.sh tests/test_protection.sh` passes the auditing cases on 24.04 and 26.04

## 5. Wizard, docs and full suite

- [x] 5.1 Tests first: update `tests/test_wizard.sh`'s pty script with the new answers (allowlist, reboot yes, time) and expect the new keys in the saved answers file. Run it and confirm it fails before 2.2/3.3 wizard code exists, or passes once it does. Verify `tests/run.sh tests/test_wizard.sh` passes
- [x] 5.2 Update `README.md`: the three components and the profiles that include them, the answer keys `SF_CROWDSEC_ALLOWLIST`, `SF_UPGRADES_REBOOT` and `SF_UPGRADES_REBOOT_TIME`, what changes on the server (apt source and key, nftables tables, apt drop-in, audit rules, lynis timer), doctor's WARN/INFO lines, and how to recover from a self-ban (`cscli decisions delete --ip`). Verify each documented command against the code
- [x] 5.3 Tick phase 2 in `docs/ROADMAP.md` with `_(change minimal-protection)_`, rewriting items in one line where the implementation diverged (nginx collection moved to phase 3, `noble` suite on 26.04). Verify the file reads correctly
- [x] 5.4 Integration: run `shellcheck -S warning -x -P SCRIPTDIR bin/server-forge lib/*.sh components/*.sh tools/install.sh tests/*.sh`, `tests/run.sh` and `BASE=ubuntu:26.04 tests/run.sh`, and verify that all are clean and green

## Workflow follow-up

- Before a release, run one install on a real 24.04 and 26.04 VM to cover auditd rule loading and the automatic reboot.
- Archive the change after review.
