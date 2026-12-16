# firewall Specification

## Purpose

Define the UFW policy and rules, and how doctor checks them.

## Requirements

### Requirement: UFW policy
`ufw` SHALL install UFW, set default deny incoming and allow outgoing, allow the port sshd listens on now and `SF_SSH_PORT/tcp`, allow each entry of `SF_UFW_ALLOW` (space-separated `port/proto`, validated before any change), and enable UFW non-interactively.

#### Scenario: Current SSH port stays open
- **WHEN** sshd listens on 22 and `SF_SSH_PORT=2222`
- **THEN** after `ufw`, UFW is active and allows both 22/tcp and 2222/tcp

#### Scenario: Invalid extra rule
- **WHEN** `SF_UFW_ALLOW="80/tcp http"`
- **THEN** the run exits ≠ 0 at validation and UFW is unchanged

### Requirement: Firewall doctor
`doctor` SHALL check that UFW is active, that incoming is denied by default, and that `SF_SSH_PORT/tcp` is allowed.

#### Scenario: UFW disabled
- **WHEN** `ufw disable` runs after install
- **THEN** `doctor` prints a FAIL line for the firewall and exits ≠ 0
