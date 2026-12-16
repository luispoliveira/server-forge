# intrusion-prevention Specification

## Purpose

Ban hostile sources found in the server's logs (SSH brute force first) at the firewall, without ever banning the
addresses the owner lists, and let `doctor` check that the engine and the bouncer work.

## Requirements

### Requirement: CrowdSec from the official repository
`crowdsec` SHALL install `crowdsec` and `crowdsec-firewall-bouncer-nftables` from CrowdSec's official apt repository.
It SHALL write the repository's source file itself and SHALL refuse to install when the downloaded repository key
does not match the sha256 kept in server-forge. It SHALL NOT run a downloaded install script.

#### Scenario: Packages from the official repository
- **WHEN** `crowdsec` has been applied
- **THEN** `dpkg -s crowdsec crowdsec-firewall-bouncer-nftables` succeeds and `apt-cache policy crowdsec` shows the installed version coming from `packagecloud.io/crowdsec`

#### Scenario: Key mismatch
- **WHEN** the downloaded repository key's sha256 differs from the pinned one
- **THEN** the `crowdsec` apply fails with a message naming the key, no apt source for CrowdSec is left in place, and no CrowdSec package is installed

### Requirement: Collections
`crowdsec` SHALL install the hub collections `crowdsecurity/linux` and `crowdsecurity/sshd` and leave the engine and
the bouncer enabled and running.

#### Scenario: Collections installed
- **WHEN** `crowdsec` has been applied
- **THEN** `cscli collections list` shows `crowdsecurity/linux` and `crowdsecurity/sshd` as enabled and the `crowdsec` and `crowdsec-firewall-bouncer` services are active

### Requirement: Allowlist
`SF_CROWDSEC_ALLOWLIST` (space-separated IPv4/IPv6 addresses or CIDRs, empty by default) SHALL be validated before
any change. Every entry SHALL be allowlisted so CrowdSec never bans it. An entry removed from the answers SHALL be
removed from the allowlist on the next run, and other allowlists SHALL be left alone.

#### Scenario: Invalid entry
- **WHEN** `SF_CROWDSEC_ALLOWLIST="203.0.113.7 office"`
- **THEN** the run exits ≠ 0 at validation and nothing is installed

#### Scenario: Allowlisted address
- **WHEN** `SF_CROWDSEC_ALLOWLIST="203.0.113.0/24"` and `crowdsec` has been applied
- **THEN** CrowdSec's allowlist contains `203.0.113.0/24` and CrowdSec reports `203.0.113.7` as allowlisted

#### Scenario: Entry removed
- **WHEN** `crowdsec` was applied with `SF_CROWDSEC_ALLOWLIST="203.0.113.0/24 198.51.100.9"` and runs again with `SF_CROWDSEC_ALLOWLIST="203.0.113.0/24"`
- **THEN** the allowlist contains `203.0.113.0/24` and no longer `198.51.100.9`

#### Scenario: Cleared in the wizard
- **WHEN** an allowlist is saved and the wizard's allowlist question is answered `none`
- **THEN** the answers hold no allowlist entry (an empty answer keeps the saved value)

### Requirement: No Console enrollment
`crowdsec` SHALL NOT enroll the engine in the CrowdSec Console and SHALL NOT ask for an enrollment key.

#### Scenario: Not enrolled
- **WHEN** `crowdsec` has been applied
- **THEN** no answer key or secret for a Console enrollment exists and `cscli console status` does not show the engine enrolled

### Requirement: Idempotent CrowdSec apply
A second apply with the same answers SHALL change no file content, SHALL add no duplicate apt source or allowlist
entry, and SHALL leave the CrowdSec services running.

#### Scenario: Second run
- **WHEN** `install --yes --config answers.env` runs twice with `crowdsec` selected
- **THEN** the second run exits 0, there is exactly one CrowdSec apt source and the allowlist is unchanged

### Requirement: CrowdSec doctor
`doctor` SHALL check that the `crowdsec` and the firewall bouncer services are active, that the bouncer is registered
with the engine, and that the `crowdsecurity/sshd` collection is installed.

#### Scenario: Bouncer stopped
- **WHEN** the firewall bouncer service is stopped after install
- **THEN** `doctor` prints a FAIL line for the bouncer and exits ≠ 0

### Requirement: CrowdSec uninstall
`uninstall crowdsec` SHALL purge the CrowdSec packages and remove the CrowdSec apt source, its key and the nftables rules
the bouncer created. It SHALL leave UFW and its rules unchanged.

#### Scenario: Uninstall keeps the firewall
- **WHEN** `server-forge uninstall crowdsec` runs after a `minimal` install
- **THEN** `dpkg -s crowdsec` fails, the CrowdSec apt source is gone, and `ufw status` is identical to before
