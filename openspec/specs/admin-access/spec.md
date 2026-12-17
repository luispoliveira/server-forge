# admin-access Specification

## Purpose

Define how the server is reached: the admin user, sudo, SSH keys, the SSH hardening and port, and the guards against lockout.

## Requirements

### Requirement: Admin user
`admin-user` SHALL create `SF_ADMIN_USER` (required, lowercase `[a-z_][a-z0-9_-]*`, not `root`) with a home and `/bin/bash` when missing, add it to group `sudo`, and set its password from the secret in the run that creates the secret (later runs leave the password alone). sudo SHALL require the password (no `NOPASSWD` rule is written).

#### Scenario: Existing user
- **WHEN** the user already exists
- **THEN** it is not recreated, it is in group `sudo` and its home is untouched apart from `~/.ssh/authorized_keys`

### Requirement: Admin SSH keys
`admin-user` SHALL write to the admin's `~/.ssh/authorized_keys` the key in `SF_ADMIN_PUBKEY` (when set) and every key in `/root/.ssh/authorized_keys`, without duplicate lines and keeping lines already there; `~/.ssh` mode 0700, the file 0600, owned by the admin. When the result has no key, the run SHALL exit ≠ 0 before any SSH change. A `SF_ADMIN_PUBKEY` that `ssh-keygen -l -f` rejects SHALL stop the run at validation.

#### Scenario: Keys copied from root
- **WHEN** root has one key and `SF_ADMIN_PUBKEY` is empty
- **THEN** the admin's `authorized_keys` has that key, mode 0600

#### Scenario: No key anywhere
- **WHEN** root has no keys and `SF_ADMIN_PUBKEY` is empty
- **THEN** the run exits ≠ 0 and no SSH drop-in is written

### Requirement: SSH hardening drop-in
`ssh` SHALL write `/etc/ssh/sshd_config.d/00-server-forge.conf` with `Port SF_SSH_PORT` (default 2222, 1–65535), `PermitRootLogin no`, `PasswordAuthentication no`, `KbdInteractiveAuthentication no`, `PubkeyAuthentication yes`, `AllowUsers SF_ADMIN_USER`, `MaxAuthTries 3`, `X11Forwarding no`, `ClientAliveInterval 300`, `ClientAliveCountMax 2` and `LogLevel VERBOSE`, and no `KexAlgorithms`, `Ciphers` or `MACs` line.

#### Scenario: Effective config
- **WHEN** `ssh` has been applied with `SF_SSH_PORT=2222`
- **THEN** `sshd -T` reports `port 2222`, `permitrootlogin no`, `passwordauthentication no`

### Requirement: SSH reload
`ssh` SHALL validate with `sshd -t` and remove the drop-in when validation fails. It SHALL then run `systemctl daemon-reload` and restart `ssh.socket` when it is enabled, else reload `ssh.service`.

#### Scenario: Listening port
- **WHEN** `ssh` has been applied with `SF_SSH_PORT=2222`
- **THEN** something listens on TCP 2222 and nothing on 22

#### Scenario: Invalid config
- **WHEN** `sshd -t` fails on the new drop-in
- **THEN** the drop-in is removed and the run exits ≠ 0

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
