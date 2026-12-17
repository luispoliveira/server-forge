# firewall Specification

## Purpose

Define the UFW policy and rules, and how doctor checks them.

## Requirements

### Requirement: UFW policy
`ufw` SHALL install UFW, set default deny incoming and allow outgoing, allow the port sshd listens on now and `SF_SSH_PORT/tcp`, allow each entry of `SF_UFW_ALLOW` (space-separated `port/proto`, validated before any change), and enable UFW non-interactively. While public SSH is closed by `tailscale`, the two SSH ports SHALL be allowed only on the `tailscale0` interface and no public SSH rule SHALL be added.

#### Scenario: Current SSH port stays open
- **WHEN** sshd listens on 22 and `SF_SSH_PORT=2222`
- **THEN** after `ufw`, UFW is active and allows both 22/tcp and 2222/tcp

#### Scenario: Invalid extra rule
- **WHEN** `SF_UFW_ALLOW="80/tcp http"`
- **THEN** the run exits ≠ 0 at validation and UFW is unchanged

#### Scenario: Public SSH closed
- **WHEN** public SSH is closed by `tailscale` and `ufw` runs again with `SF_SSH_PORT=2222`
- **THEN** UFW allows 2222/tcp on `tailscale0` and has no rule allowing 2222/tcp from anywhere

### Requirement: Firewall doctor
`doctor` SHALL check that UFW is active, that incoming is denied by default, and that `SF_SSH_PORT/tcp` is allowed; while public SSH is closed by `tailscale`, it SHALL check that `SF_SSH_PORT/tcp` is allowed on `tailscale0`.

#### Scenario: UFW disabled
- **WHEN** `ufw disable` runs after install
- **THEN** `doctor` prints a FAIL line for the firewall and exits ≠ 0

#### Scenario: SSH allowed on the tailnet only
- **WHEN** public SSH is closed by `tailscale`
- **THEN** `doctor` prints a PASS line for the SSH port on `tailscale0` and no FAIL line for the firewall
