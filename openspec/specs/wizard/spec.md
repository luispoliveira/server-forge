# wizard Specification

## Purpose

Define the interactive wizard: the gum TUI with its plain fallback, the questions and their defaults, and how secrets are handled.

## Requirements

### Requirement: gum with plain fallback
On a terminal, the wizard SHALL use gum v2.0.2: an existing `gum` on the PATH, or the release downloaded into `/opt/server-forge/.cache/` and checked against the sha256 pinned in the repo for x86_64 and arm64. When gum cannot be had (download failure, checksum mismatch, other architecture) or `SF_UI=plain`, the wizard SHALL use plain prompts read from `/dev/tty`, after one line saying so, and the run SHALL continue.

#### Scenario: Download fails
- **WHEN** the gum URL is unreachable
- **THEN** the wizard prints one notice line and asks its questions with plain prompts

#### Scenario: Checksum mismatch
- **WHEN** the downloaded archive does not match the pinned sha256
- **THEN** the archive is deleted, gum is not run, and the plain prompts are used

### Requirement: Wizard flow
Without `--yes`, on a terminal, `install` and `plan` SHALL ask, in order: the profile (default `minimal` or the saved answer), the components (multi-select, preselected from the profile), then the questions of each selected component in run order. Each question SHALL default to the value from `--config`, else the saved answers, else the component default. The wizard SHALL end with a summary of the answers before the plan.

#### Scenario: Defaults from the saved answers
- **WHEN** `/etc/server-forge/answers.env` has `SF_SSH_PORT=2200` and the wizard runs
- **THEN** the SSH port question defaults to 2200

### Requirement: Secrets
The admin password SHALL be asked as hidden input; an empty answer generates 24 random alphanumerics. Without a terminal it SHALL be generated. It SHALL be written to `/etc/server-forge/secrets` (owner root, mode 0600), never to the answers file or the logs, and printed once when it was generated in that run: before server-shell runs when that component is applied, otherwise at the end of `install`. An existing secret SHALL be kept on later runs.

#### Scenario: Headless install
- **WHEN** `install --yes --config answers.env` runs on a fresh server
- **THEN** `/etc/server-forge/secrets` is mode 0600 with `ADMIN_PASSWORD=` and `answers.env` has no password
