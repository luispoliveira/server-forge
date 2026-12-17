# Proposal

## Why

Second half of phase 4 of `docs/ROADMAP.md`: the `web` profile cannot keep a Node app running across reboots, and no
server has backups.

## What Changes

- New component `node` (profile `web`): PM2 for the admin user, on top of the Node 26 that server-shell already
  installs with mise, started at boot by a systemd unit that survives Node and PM2 upgrades. Needs `server-shell`.
- New component `backups` (no profile, picked by hand): restic to an SFTP storage box with a key server-forge
  generates, daily systemd timer, `pg_dumpall` before the snapshot when PostgreSQL is installed, retention
  7 daily / 4 weekly / 6 monthly, `doctor` checks the age of the last snapshot.
- New answer keys `SF_BACKUP_HOST`, `SF_BACKUP_USER`, `SF_BACKUP_PORT`, `SF_BACKUP_REPO`, `SF_BACKUP_PATHS`.
- New secret `BACKUP_PASSWORD` (restic repository password), shown once.
- The run order gains `node backups` at the end.
- `docs/ROADMAP.md`: the `node` item is rewritten (Node comes from server-shell; the component is PM2).

## Capabilities

### New Capabilities
- `app-runtime`: PM2 process manager for the admin user's Node apps.
- `backups`: scheduled, encrypted, off-server backups with restic.

### Modified Capabilities
- `cli`: run order and the `web` profile selection.

## Impact

- `components/node.sh`, `components/backups.sh`, the backup script installed by `backups` (new), `bin/server-forge`,
  `tests/`, `README.md`, `docs/ROADMAP.md`.
- New packages: `restic` from the Ubuntu archive. PM2 from npm through mise (admin's home, not root).
- Depends on change `databases` (its `cli` delta and PostgreSQL for the dump hook). Start after it is archived.

## Open Questions

None. Decided with the owner on 2026-12-17 (explore session); see design.md. Defaults chosen in the design (backup
time, doctor age limit, default port and repository path) are listed there for review.
