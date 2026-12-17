# private-network Specification

## Purpose

Join the server to the owner's Tailscale tailnet and, when the owner asks, make SSH reachable only through the tailnet
without ever locking the owner out.

## Requirements

### Requirement: Optional component
`tailscale` SHALL be listed in no profile; it SHALL run only when selected with `SF_COMPONENTS` or in the wizard's
component list. Its only saved answer SHALL be `SF_TAILSCALE_CLOSE_SSH` (`yes` or `no`, default `no`); any other value
SHALL exit ≠ 0 at validation, before any change.

#### Scenario: Not in a profile
- **WHEN** `SF_PROFILE=web` and no `SF_COMPONENTS`
- **THEN** the selection does not contain `tailscale`

#### Scenario: Invalid close answer
- **WHEN** `SF_COMPONENTS="ufw ssh tailscale"` and `SF_TAILSCALE_CLOSE_SSH=maybe`
- **THEN** the run exits ≠ 0 at validation and nothing is installed

### Requirement: Tailscale repository and package
`tailscale` SHALL add Tailscale's stable apt repository with its signing key checked against a sha256 kept in the
repo, and install the `tailscale` package with tailscaled enabled and running. A key whose sha256 does not match SHALL
make the apply exit ≠ 0, naming the key, with no apt source written.

#### Scenario: Key mismatch
- **WHEN** the downloaded key's sha256 differs from the pinned one
- **THEN** the apply exits ≠ 0, the message names the key, and no Tailscale apt source exists

#### Scenario: Installed
- **WHEN** `tailscale` has been applied
- **THEN** the `tailscale` package is installed and `tailscaled` is active

### Requirement: Join with an auth key
When the node is not yet logged in to a tailnet, `tailscale` SHALL join with the auth key from `SF_TAILSCALE_AUTHKEY`
(environment or `--config`) or, on a terminal, asked as hidden input, using the server's hostname as the node name.
When the node is already logged in, or when the run reopens public SSH, no key SHALL be needed; without a key no join
SHALL run.

#### Scenario: Missing key without a terminal
- **WHEN** `install --yes` selects `tailscale`, the node has not joined and `SF_TAILSCALE_AUTHKEY` is empty
- **THEN** the run exits ≠ 0 at validation, naming `SF_TAILSCALE_AUTHKEY`, before any change

#### Scenario: Already joined
- **WHEN** the node is logged in and `install --yes` runs without `SF_TAILSCALE_AUTHKEY`
- **THEN** the run exits 0 and no join is attempted

#### Scenario: Key passed in --config
- **WHEN** `SF_TAILSCALE_AUTHKEY` is a line of the `--config` file
- **THEN** it is not written to `/etc/server-forge/answers.env`

### Requirement: Auth key never stored
server-forge SHALL NOT write the auth key to the answers file, the secrets file, the log or any file left on disk,
and SHALL NOT pass it on a command line.

#### Scenario: Key not on disk
- **WHEN** `tailscale` has been applied with `SF_TAILSCALE_AUTHKEY=tskey-auth-TEST`
- **THEN** `tskey-auth-TEST` appears in none of `/etc/server-forge/answers.env`, `/etc/server-forge/secrets` and
  `/var/log/server-forge.log`

### Requirement: Close public SSH
With `SF_TAILSCALE_CLOSE_SSH=yes` and public SSH open, `tailscale` SHALL allow `SF_SSH_PORT/tcp` on `tailscale0`, ask
on a terminal for a login with `ssh -p PORT USER@TAILNET-IP`, and only after "yes" delete the public `SF_SSH_PORT/tcp`
rule and record that public SSH is closed. "no" SHALL exit ≠ 0 with public SSH still allowed.

#### Scenario: Login confirmed
- **WHEN** the user confirms the tailnet login
- **THEN** UFW allows `SF_SSH_PORT/tcp` on `tailscale0` only, and the state records that public SSH is closed

#### Scenario: Login not confirmed
- **WHEN** the user answers "no" to the tailnet login check
- **THEN** the run exits ≠ 0 and UFW still allows `SF_SSH_PORT/tcp` from anywhere

### Requirement: Closing needs a terminal and the firewall
When closing public SSH would happen in this run and `ufw` is neither installed nor selected, or there is no terminal
(or `--yes`), the run SHALL exit ≠ 0 at validation, before any change, naming what is missing. When public SSH is already
closed, `--yes` runs (including `update`) SHALL succeed.

#### Scenario: Close refused with --yes
- **WHEN** `install --yes` with `SF_TAILSCALE_CLOSE_SSH=yes` and public SSH open
- **THEN** the run exits ≠ 0 before any change and UFW still allows `SF_SSH_PORT/tcp` from anywhere

#### Scenario: Close refused without ufw
- **WHEN** `SF_COMPONENTS="admin-user ssh tailscale"`, `ufw` is not installed and `SF_TAILSCALE_CLOSE_SSH=yes`
- **THEN** the run exits ≠ 0 at validation, naming `ufw`, before any change

#### Scenario: Update keeps it closed
- **WHEN** public SSH is closed and `server-forge update` runs
- **THEN** the run exits 0 and UFW still allows `SF_SSH_PORT/tcp` only on `tailscale0`

### Requirement: Reopen public SSH
With `SF_TAILSCALE_CLOSE_SSH=no` while public SSH is closed, `tailscale` SHALL allow `SF_SSH_PORT/tcp` from anywhere
again, delete the `tailscale0` SSH rule and remove the closed record from the state. Reopening SHALL come before any
join and SHALL work when the node is logged out of the tailnet and no auth key is given.

#### Scenario: Reopen
- **WHEN** public SSH is closed and `install --yes` runs with `SF_TAILSCALE_CLOSE_SSH=no`
- **THEN** UFW allows `SF_SSH_PORT/tcp` from anywhere, has no `tailscale0` SSH rule, and the state no longer records
  the close

#### Scenario: Reopen with the node out of the tailnet
- **WHEN** public SSH is closed, the node is logged out (e.g. its key expired) and `install --yes` runs with
  `SF_TAILSCALE_CLOSE_SSH=no` and no `SF_TAILSCALE_AUTHKEY`
- **THEN** the run exits 0, UFW allows `SF_SSH_PORT/tcp` from anywhere, and no join is attempted

### Requirement: Uninstall guard
`uninstall tailscale` (and `uninstall` without a name) SHALL refuse to uninstall `tailscale` while public SSH is closed,
exit ≠ 0, keep it in the state and say to set `SF_TAILSCALE_CLOSE_SSH=no` and run `install` first. Otherwise it SHALL
log the node out of the tailnet (failure ignored), purge the package and remove its apt source and key.

#### Scenario: Refused while closed
- **WHEN** public SSH is closed and `uninstall tailscale` runs
- **THEN** the run exits ≠ 0, the message names `SF_TAILSCALE_CLOSE_SSH=no`, tailscale stays installed and in the state

#### Scenario: Uninstall without a name
- **WHEN** public SSH is closed and `uninstall` runs without a name
- **THEN** the run exits ≠ 0 naming `SF_TAILSCALE_CLOSE_SSH=no`, and tailscale stays in the state

#### Scenario: Uninstall when open
- **WHEN** public SSH is open and `uninstall tailscale` runs
- **THEN** the `tailscale` package and its apt source are gone and UFW still allows `SF_SSH_PORT/tcp` from anywhere

### Requirement: Tailscale doctor
`doctor` SHALL check that tailscaled is active and the node is connected to the tailnet, print the node's tailnet IPv4
as `INFO`, and, while public SSH is closed, check that UFW has no public rule for `SF_SSH_PORT` (with or without
`/tcp`).

#### Scenario: Daemon stopped
- **WHEN** `systemctl stop tailscaled` runs after install
- **THEN** `doctor` prints a FAIL line for tailscale and exits ≠ 0

#### Scenario: Public rule added by hand
- **WHEN** public SSH is closed and `ufw allow SF_SSH_PORT/tcp` is run by hand
- **THEN** `doctor` prints a FAIL line saying public SSH is open and exits ≠ 0
