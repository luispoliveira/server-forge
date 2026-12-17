# Proposal

## Why

Completes phase 3 of `docs/ROADMAP.md`: the `web` profile still installs no web server, and the servers cannot be
monitored.

## What Changes

- New component `nginx` (profiles `web`, `docker-host`): distro nginx and certbot, hardened defaults, UFW 80/443,
  CrowdSec's nginx collection and log acquisition when CrowdSec is there.
- New component `zabbix-agent` (no profile, picked by hand): agent 2, 7.0 or 8.0, optional PSK, UFW 10050 from the
  Zabbix server only.
- New answer keys `SF_ZABBIX_SERVER`, `SF_ZABBIX_VERSION`, `SF_ZABBIX_HOSTNAME`, `SF_ZABBIX_PSK`.
- The run order gains `nginx zabbix-agent`.

## Capabilities

### New Capabilities
- `web-server`: nginx and certbot with hardened defaults.
- `monitoring`: Zabbix agent 2.

### Modified Capabilities
- `cli`: run order.

## Impact

- `components/nginx.sh`, `components/zabbix-agent.sh` (new), `bin/server-forge`, `tests/`, `README.md`,
  `docs/ROADMAP.md`.
- New downloads: `repo.zabbix.com` apt repository.
- Depends on change `docker-host` (its `cli` delta and run order).

## Open Questions

None. Decided with the owner on 2026-12-16; see design.md.
