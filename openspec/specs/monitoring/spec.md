# monitoring Specification

## Purpose

Install Zabbix agent 2 from Zabbix's repository so that only the Zabbix server can reach it, optionally over
PSK, without downgrading an installed agent, and let `doctor` check it.

## Requirements

### Requirement: Zabbix agent 2 from the official repository
`zabbix-agent` (no profile) SHALL install `zabbix-agent2` of the version `SF_ZABBIX_VERSION` (`7.0`, the default, or
`8.0`) from `repo.zabbix.com`, refusing a repository key that does not match the sha256 kept in server-forge.

#### Scenario: Each version on each release
- **WHEN** 7.0 or 8.0 is applied on 24.04 or 26.04
- **THEN** `zabbix_agent2 -V` reports that version and the service is active

### Requirement: Agent answers
`SF_ZABBIX_SERVER` SHALL be a single IPv4 or IPv6 address and is required; `SF_ZABBIX_HOSTNAME` SHALL default to the
server's hostname (`SF_HOSTNAME` when set). The agent SHALL use them as `Server`, `ServerActive` and `Hostname`.
Invalid answers SHALL stop the run before any change.

#### Scenario: Missing server
- **WHEN** `install --yes` selects `zabbix-agent` without `SF_ZABBIX_SERVER`
- **THEN** it exits ≠ 0 and nothing changes

### Requirement: Port 10050 from the server only
`zabbix-agent` SHALL allow 10050/tcp in UFW from `SF_ZABBIX_SERVER` only, and SHALL remove its earlier rule when the
address changes.

#### Scenario: Server address changes
- **WHEN** `install` runs again with another address
- **THEN** only the new address is allowed on 10050

### Requirement: Optional PSK
`SF_ZABBIX_PSK` SHALL be `yes` or `no` (default `no`). With `yes` the agent SHALL require PSK encryption both ways,
with a generated key kept in the secrets file (never in answers or logs), and `install` SHALL print the identity and
key once, in the run that generated it. With `no` the plan SHALL say that traffic is not encrypted.

#### Scenario: PSK on
- **WHEN** `SF_ZABBIX_PSK=yes` is applied twice
- **THEN** the key is the same after both runs, is printed only by the first and is not in the log

#### Scenario: PSK turned off
- **WHEN** a later run has `SF_ZABBIX_PSK=no`
- **THEN** the agent no longer uses TLS

### Requirement: No downgrade
When agent 8.0 is installed and `SF_ZABBIX_VERSION` is `7.0`, validation SHALL fail before any change and say to run
`server-forge uninstall zabbix-agent` first.

#### Scenario: Downgrade refused
- **WHEN** 7.0 is answered on a server with 8.0
- **THEN** it exits ≠ 0 and 8.0 is still installed

### Requirement: Agent doctor and uninstall
`doctor` SHALL check that the agent is active, points at `SF_ZABBIX_SERVER` and that UFW allows it.
`uninstall zabbix-agent` SHALL remove the package, repository, key, PSK file and its UFW rule.

#### Scenario: Uninstall
- **WHEN** `uninstall zabbix-agent` runs
- **THEN** nothing allows 10050 and the package is gone
