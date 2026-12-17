# Proposal

## Why

The admin reaches the server only through a public SSH port, guarded by keys, UFW and CrowdSec. Phase 5 of the roadmap
asks for an optional private path: join the server to the owner's tailnet and, when the owner chooses, close public
SSH so it is reachable only through the tailnet. This must not break the project's rule of never locking the owner
out, or the rule that uninstall never reopens access.

## What Changes

- New optional component `tailscale` (in no profile; selected with `SF_COMPONENTS` or in the wizard): Tailscale from
  its official apt repository (key pinned by sha256), joined to the tailnet with an auth key.
- The auth key is asked as hidden input in the wizard or read from `SF_TAILSCALE_AUTHKEY` (environment or `--config`).
  It is needed only while the server has not joined, and server-forge never writes it anywhere (answers file, secrets
  file, logs, process list).
- New answer `SF_TAILSCALE_CLOSE_SSH` (`no` by default). With `yes`, after a login over the tailnet is confirmed on a
  terminal, public SSH is closed: UFW allows the SSH port only on the `tailscale0` interface. With `--yes` the close
  is refused, because nobody can confirm the login. Setting it back to `no` and running `install` reopens public SSH.
- While public SSH is closed, `ufw` and `ssh` keep the SSH rules on `tailscale0`: a later `install`/`update` neither
  reopens public SSH nor fails the SSH lockout guard.
- `uninstall tailscale` is refused while public SSH is closed by it, and says how to reopen it first.
- `doctor` checks that tailscaled runs and the node is connected, shows the tailnet IPv4, and checks that public SSH
  stays closed when it should be.
- Out of scope: Tailscale SSH (OpenSSH stays the SSH server), allowing services other than SSH over the tailnet,
  CrowdSec allowlisting of tailnet addresses (left to `SF_CROWDSEC_ALLOWLIST`, documented in the README).

## Capabilities

### New Capabilities
- `private-network`: joining the server to a Tailscale tailnet, closing and reopening public SSH in favour of the
  tailnet, its doctor checks and its uninstall guard.

### Modified Capabilities
- `cli`: the fixed run order gains `tailscale` right after `ssh`.
- `firewall`: while public SSH is closed, the SSH ports are allowed only on `tailscale0`, and doctor checks that rule
  instead of the public one.
- `admin-access`: the lockout guard accepts the `tailscale0` SSH rule while public SSH is closed, and the login check
  then points at the tailnet address and deletes the previous port's `tailscale0` rule.

## Impact

- New `components/tailscale.sh`, `tests/test_tailscale.sh`.
- `bin/server-forge` (`ORDER`), `components/ufw.sh`, `components/ssh.sh`, `lib/common.sh` (a shared helper for the SSH
  UFW rule and a new state line meaning "public SSH closed").
- New external apt repository `pkgs.tailscale.com` (key sha256 pinned in the repo). No new runtime dependency for
  server-forge itself.
- `README.md` (component, answers, auth key, closing/reopening SSH, CrowdSec note), `docs/ROADMAP.md`.
- Open questions this change depends on: none. Whether `pkgs.tailscale.com` publishes a `resolute` suite is checked
  during implementation (see design.md); it changes no behaviour in the specs.
