# Tasks

## 1. Shared SSH rule and run order

- [x] 1.1 Write tests first: in `tests/test_cli.sh`, `SF_COMPONENTS="crowdsec tailscale ssh ufw"` plans in the order `ufw ssh tailscale crowdsec` and `SF_PROFILE=web` does not select `tailscale`; in `tests/test_apply.sh` (or `test_lockout.sh`), with `ssh-private` written to the state by hand, a second `install --yes` of `ufw ssh` adds `2222/tcp` only on `tailscale0` (no public rule), the `ssh` guard passes and `doctor` prints PASS for the SSH port on `tailscale0`; without `ssh-private` the existing firewall/lockout tests stay unchanged. Verify the new cases fail.
- [x] 1.2 Add `ssh_ufw_rule PORT` to `lib/common.sh` (D2) and document the `ssh-private` state line next to `component`/`ufw-rule`; add `tailscale` after `ssh` in `ORDER` (`bin/server-forge`); make `ufw_rules`/`doctor_ufw` (`components/ufw.sh`) and the guard, login host and previous-port deletion in `components/ssh.sh` use it. Verify 1.1 passes and `shellcheck -S warning` is clean.

## 2. Component: repo, package, join, auth key

- [x] 2.1 Write tests first in `tests/test_tailscale.sh` with the stub `tailscale` CLI (D8): invalid `SF_TAILSCALE_CLOSE_SSH` refused at validation; `--yes` without `SF_TAILSCALE_AUTHKEY` on a logged-out node refused naming the key, nothing installed; key mismatch (`TAILSCALE_KEY_SHA256=0000`) fails naming the key with no source left; install with `SF_TAILSCALE_AUTHKEY=tskey-auth-TEST` installs the package, `tailscaled` active, one `up` with `--hostname` and a `file:` key; the key is in none of answers.env, secrets, the log; a second run without the key exits 0 with no new `up` and identical `ufw status numbered`; `plan` changes nothing. Verify they fail.
- [x] 2.2 Pin the key: fetch Tailscale's stable Ubuntu key, record its sha256 and fingerprint in `components/tailscale.sh`, and check whether `pkgs.tailscale.com/stable/ubuntu/dists/resolute` exists to choose the suite (D6). Verify by `sha256sum` of the download matching the pinned value.
- [x] 2.3 Implement `components/tailscale.sh`: metadata (`PROFILES=""`, `KEYS="SF_TAILSCALE_CLOSE_SSH"`), `defaults_`, `ask_` (close yes/no; hidden auth key only when logged out), `validate_` (D4, D5), `plan_`, `apply_` (repo, package, join with a temp key file), `doctor_` (active, connected, INFO tailnet IPv4). Verify 2.1 passes on 24.04 and shellcheck is clean.

## 3. Close and reopen public SSH

- [x] 3.1 Write tests first in `tests/test_tailscale.sh`: through the pty with `SF_TAILSCALE_CLOSE_SSH=yes`, answering "no" exits ≠ 0 with public `2222/tcp` still allowed and no `ssh-private`; answering "yes" leaves `2222/tcp` only on `tailscale0` and `ssh-private` in the state; `install --yes` with `yes` on an open server is refused before any change; `update` while closed exits 0 and stays closed; a hand-made `ufw allow 2222/tcp` makes `doctor` FAIL; `SF_TAILSCALE_CLOSE_SSH=no` + `install --yes` reopens (public rule back, no `tailscale0` rule, no `ssh-private`); port change 2222→2200 while closed ends with only `2200/tcp` on `tailscale0`. Verify they fail.
- [x] 3.2 Implement the close/reopen transitions in `apply_tailscale` (D3) and the closed-state doctor check. Verify 3.1 passes and a second identical run changes no UFW rule or state line.

## 4. Uninstall

- [x] 4.1 Write tests first: `uninstall tailscale` while `ssh-private` exits ≠ 0, names `SF_TAILSCALE_CLOSE_SSH=no`, keeps the package and the state line; after reopening, `uninstall tailscale` purges the package, removes the source and key, and public `2222/tcp` is still allowed. Verify they fail.
- [x] 4.2 Implement `uninstall_tailscale` (D7). Verify 4.1 passes.

## 5. Docs and full verification

- [x] 5.1 Update `README.md`: the `tailscale` component (in no profile), `SF_TAILSCALE_CLOSE_SSH`, `SF_TAILSCALE_AUTHKEY` (environment/`--config`, never saved), closing and reopening public SSH, recovery through the provider's console, the uninstall guard, and the `100.64.0.0/10` CrowdSec allowlist note. Update `CLAUDE.md` layout if it lists the state line types. Verify every documented command and key exists in the code.
- [x] 5.2 Update `docs/ROADMAP.md`: tick the tailscale item with `_(change tailscale)_` (rewritten in one line to match the implementation) and move "NGINX site templates / `site add`" out of phase 5 as an open idea (owner decision, 2026-12-17). Verify the file renders the phase 5 list correctly.
- [x] 5.3 Run `shellcheck -S warning -x -P SCRIPTDIR bin/server-forge lib/*.sh components/*.sh tools/install.sh tests/*.sh`, `tests/run.sh` and `BASE=ubuntu:26.04 tests/run.sh`. Verify all pass on both releases.

## Workflow follow-up

- Before a release, join a real 24.04 and 26.04 VM to a tailnet, close and reopen public SSH once (ROADMAP risks).
- Archive the change after review.
