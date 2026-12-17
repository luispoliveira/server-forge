# Spec Delta

## MODIFIED Requirements

### Requirement: Lockout guards before writing
Before writing, `ssh` SHALL check that the admin user has at least one key and, when UFW is active, that UFW allows `SF_SSH_PORT/tcp` (on `tailscale0` while public SSH is closed by `tailscale`); a failed check SHALL exit ≠ 0 with nothing written.

#### Scenario: Firewall would block the new port
- **WHEN** UFW is active and does not allow `SF_SSH_PORT/tcp`
- **THEN** the run exits ≠ 0 and no drop-in is written

#### Scenario: Tailnet rule accepted
- **WHEN** public SSH is closed by `tailscale` and UFW allows `SF_SSH_PORT/tcp` only on `tailscale0`
- **THEN** the guard passes and `ssh` applies

### Requirement: Login check
On a terminal without `--yes`, after the reload `ssh` SHALL ask the user to log in with `ssh -p PORT USER@HOST` from a new terminal, where HOST is the tailnet IPv4 while public SSH is closed by `tailscale`. "no" SHALL remove the drop-in, reload sshd and exit ≠ 0 with the previous port listening. Only after this step SHALL the UFW rule for the previous port (on `tailscale0` while public SSH is closed) be deleted, when it differs from the new one.

#### Scenario: Login check fails
- **WHEN** the user answers "no" to the login check
- **THEN** the drop-in is gone, sshd listens on the previous port and UFW still allows it

#### Scenario: Port change on the tailnet
- **WHEN** public SSH is closed, `SF_SSH_PORT` changes from 2222 to 2200 and the user confirms the login
- **THEN** UFW allows 2200/tcp on `tailscale0`, has no rule for 2222/tcp, and has no public rule for either port
