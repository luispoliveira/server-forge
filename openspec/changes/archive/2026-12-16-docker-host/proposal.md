# Proposal

## Why

The `docker-host` profile installs nothing beyond `minimal` today. Phase 3 of `docs/ROADMAP.md` starts with the two
pieces that make a server usable for containers: Docker from its official repository, with ports closed to the
internet by default, and the admin user's shell from server-shell.

## What Changes

- New component `docker` (profile `docker-host`): official apt repository with a pinned key, Compose v2, a
  `daemon.json` that publishes ports on 127.0.0.1 by default, admin user in group `docker`.
- New component `server-shell` (profiles `web`, `docker-host`, `db`): runs server-shell's installer as the admin user,
  only on a terminal (its apt packages need the admin's sudo password).
- A component can be skipped: it prints `SKIP` with the reason and is not recorded in the state.
- The run order gains `docker` and, last of all, `server-shell`.
- The generated admin password is shown before server-shell asks for it.

## Capabilities

### New Capabilities
- `containers`: Docker Engine and Compose, closed-by-default port publishing, docker group.
- `user-shell`: server-shell for the admin user.

### Modified Capabilities
- `cli`: run order; skipped components.
- `wizard`: when the generated admin password is shown.

## Impact

- `components/docker.sh`, `components/server-shell.sh` (new), `bin/server-forge`, `tests/`, `README.md`,
  `docs/ROADMAP.md`.
- New downloads: Docker's apt repository; server-shell's `install.sh` (owner's repository, not pinned).
- Members of group `docker` can get root without a password.

## Open Questions

None. Decided with the owner on 2026-12-16; see design.md.
