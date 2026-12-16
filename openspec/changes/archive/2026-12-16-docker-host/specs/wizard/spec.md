## MODIFIED Requirements

### Requirement: Secrets
The admin password SHALL be asked as hidden input; an empty answer generates 24 random alphanumerics. Without a terminal it SHALL be generated. It SHALL be written to `/etc/server-forge/secrets` (owner root, mode 0600), never to the answers file or the logs, and printed once when it was generated in that run: before server-shell runs when that component is applied, otherwise at the end of `install`. An existing secret SHALL be kept on later runs.

#### Scenario: Headless install
- **WHEN** `install --yes --config answers.env` runs on a fresh server
- **THEN** `/etc/server-forge/secrets` is mode 0600 with `ADMIN_PASSWORD=` and `answers.env` has no password
