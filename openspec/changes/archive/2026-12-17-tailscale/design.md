# Design

## Context

See proposal.md for the motivation. Today the SSH path is owned by three components that run in this order on every
`install`/`update`:

```
ufw   -> ufw_rules(): current SSH port/tcp + SF_SSH_PORT/tcp + SF_UFW_ALLOW, added if missing, recorded as ufw-rule
ssh   -> guard: UFW active => "^PORT/tcp +ALLOW" must be in ufw status; login check; deletes old port's ufw-rule
```

UFW rules are only ever deleted when recorded as `ufw-rule <rule>` in `/var/lib/server-forge/state`. Closing public SSH
inside `tailscale` alone would not hold: the next `ufw` would add `SF_SSH_PORT/tcp` again, and `ssh`'s guard regex
does not match `2222/tcp on tailscale0  ALLOW`. So `ufw` and `ssh` must know when public SSH is closed.

## Goals / Non-Goals

**Goals:**
- One fact, in one place, says "public SSH is closed", and `ufw`, `ssh` and `tailscale` read it the same way.
- Every transition (close, reopen, port change while closed) keeps at least one working SSH path at every step.
- Container tests cover everything except a real join.

**Non-Goals:**
- Tailscale SSH, MagicDNS/exit-node/subnet-router options, ACL management.
- Detecting a tailnet outage and reopening SSH automatically (recovery is the provider's console; see Risks).

## Decisions

### D1. State line `ssh-private` is the fact; the answer is the intent
`tailscale` writes `ssh-private` to the state only after the tailnet login is confirmed, and removes it on reopen.
`ufw`, `ssh` and `doctor` read `state_has ssh-private`, never `SF_TAILSCALE_CLOSE_SSH`.
*Alternative:* read the answer directly. Rejected: on the run that first sets `yes`, `ufw` would already stop adding
public SSH before any login was confirmed, and a failed confirmation would leave the answer saying "closed" while the
firewall is open.

### D2. One helper for "the SSH rule for port N"
`lib/common.sh` gets `ssh_ufw_rule PORT`: prints `PORT/tcp`, or `in on tailscale0 to any port PORT proto tcp` when
`ssh-private` is in the state. The string is used as-is with `ufw allow`, `ufw delete allow`, `ufw show added`
(`ufw allow <rule>`) and in `ufw-rule <rule>` state lines, like zabbix's `from IP to any port 10050 proto tcp`.
`ufw_rules` uses it for the two SSH ports; `ssh` uses it for the guard (match `ufw show added`, not the `ufw status`
regex) and for deleting the previous port's rule.
*Alternative:* each component builds its own rule string. Rejected: three copies of the same string drift.

### D3. Close / reopen live in `apply_tailscale`, which owns both transitions
Order: `ufw ssh tailscale`. Close (answer `yes`, no `ssh-private`): `ufw allow <tailscale0 rule>` + record →
print `ssh -p PORT USER@$(tailscale ip -4)` → `ui_confirm` → yes: `ufw delete allow PORT/tcp` (only if recorded as
`ufw-rule`; otherwise warn that the public rule was not added by server-forge and leave it) and `state_add
ssh-private` → no: delete the `tailscale0` rule again and die with public SSH open.
Reopen (answer `no`, `ssh-private` present): `ufw` ran first and, seeing `ssh-private`, added nothing public, so
`tailscale` itself runs `ufw allow PORT/tcp` + record, then deletes the `tailscale0` rule and `state_del ssh-private`.
No login check is needed on reopen: the tailnet path stays until the public one exists.
Reopen runs **before** the join and needs no auth key: the moment it is needed is when the tailnet is gone (node key
expired, logged out, tailscaled broken) and the owner is on the provider's console. `validate_tailscale` does not ask for
the key in a reopen run, and `apply_tailscale` skips the join with a warning when there is no key.
Closing also needs `ufw` installed or selected (validation), so `ssh-private` never claims a close that UFW did not do.
In level 1 (answer `no`, never closed) `tailscale` adds no UFW rule: the public `PORT/tcp` rule already admits
traffic arriving on `tailscale0`.

### D4. Validation refuses a close without a terminal
`validate_tailscale` dies when the answer is `yes`, `ssh-private` is absent and `SF_INTERACTIVE` is empty. It runs
before any apply, so `install --yes` changes nothing. With `ssh-private` present, `--yes`/`update` pass.

### D5. Auth key: environment, `--config` or hidden prompt; never on disk or argv
`SF_TAILSCALE_AUTHKEY` is not in `KEYS`, so `save_answers` never writes it. `ask_tailscale` asks for it (hidden) only
when `tailscale status` says the node is logged out. The join runs `tailscale up --auth-key=file:<tmp>` with a `mktemp`
file (0600) removed by a trap, and `--hostname=$(hostname)`, so the key is not in the process list or the log.
"Logged in" is read from `tailscale status --json` (`BackendState` = `Running`).
*Alternative:* keep it in the secrets file. Rejected (owner decision): it is needed once.

### D6. Repository follows the crowdsec pattern
Key downloaded to a temp file, checked against `TAILSCALE_KEY_SHA256` (overridable only for the mismatch test) before
it goes to `/etc/apt/keyrings/`; deb822 `/etc/apt/sources.list.d/tailscale.sources`. Suite: `resolute` if
`pkgs.tailscale.com/stable/ubuntu/dists/resolute` exists at implementation time, else `noble` on both releases (static
Go binaries, as for CrowdSec).

### D7. Uninstall guard
`uninstall_tailscale` dies first thing when `ssh-private` is in the state; `cmd_uninstall` already keeps a component
whose uninstall fails in the state and exits ≠ 0. Otherwise `tailscale logout || true`, purge, remove source and key.

### D8. Tests: real package and daemon, stubbed CLI for the join
The test container is privileged, so `tailscaled` runs. No test can join a real tailnet, so `tests/test_tailscale.sh`
puts a stub `tailscale` in `/usr/local/sbin` (before `/usr/bin` in `PATH`) that records `up` calls, keeps a fake
`BackendState` in a file and answers `status --json` and `ip -4` (100.64.0.10). The login checks are answered through
the pty as in `test_lockout.sh`. A real join is part of the release VM check (ROADMAP risks).

## Risks / Trade-offs

- [The tailnet is down while public SSH is closed → no SSH] → closing is opt-in and needs a confirmed tailnet login;
  `doctor` FAILs when the node is not connected; README names the provider's console as the recovery path and the
  reopen procedure (`SF_TAILSCALE_CLOSE_SSH=no` + `install` from the console).
- [A manual `ufw allow PORT/tcp` reopens SSH silently] → `doctor` FAILs on a public SSH rule while `ssh-private`.
- [`ufw`/`ssh` now depend on a state line written by another component] → the dependency is one helper (D2) with one
  input (`ssh-private`); without `tailscale` nothing changes, which the existing tests keep proving.
- [Tailnet traffic to other services (e.g. zabbix over tailnet)] → out of scope; their own rules (by source IP) still
  apply on any interface.
- [CrowdSec bans a tailnet address after failed logins] → not automatic (owner decision); README suggests adding
  `100.64.0.0/10` to `SF_CROWDSEC_ALLOWLIST`.

## Migration Plan

Nothing changes for existing servers: `tailscale` is in no profile and `ssh-private` never exists until a close is
confirmed. Rollback of a close is `SF_TAILSCALE_CLOSE_SSH=no` + `install`.
