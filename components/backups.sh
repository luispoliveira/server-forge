# shellcheck shell=bash
DESCRIPTION="restic backups to an SFTP storage box, nightly, with a PostgreSQL dump"
PROFILES=""
KEYS="SF_BACKUP_HOST SF_BACKUP_USER SF_BACKUP_PORT SF_BACKUP_REPO SF_BACKUP_PATHS"

BACKUP_KEY=/root/.ssh/server-forge-backup
BACKUP_SCRIPT=/usr/local/sbin/server-forge-backup
BACKUP_UNIT=/etc/systemd/system/server-forge-backup
BACKUP_FIXED="/etc /home /root /var/www /opt /var/backups"

defaults_backups() {
  : "${SF_BACKUP_PORT:=23}" "${SF_BACKUP_REPO:=server-forge/${SF_HOSTNAME:-$(hostname)}}" "${SF_BACKUP_PATHS:=}"
}

ask_backups() {
  SF_BACKUP_HOST=$(ui_input "Storage box host (name or IP address)" "${SF_BACKUP_HOST:-}")
  SF_BACKUP_USER=$(ui_input "Storage box user" "${SF_BACKUP_USER:-}")
  SF_BACKUP_PORT=$(ui_input "Storage box SSH port" "$SF_BACKUP_PORT")
  SF_BACKUP_REPO=$(ui_input "Repository path on the box" "$SF_BACKUP_REPO")
  SF_BACKUP_PATHS=$(ui_input "Extra paths to back up (absolute, separated by spaces; empty for none)" "$SF_BACKUP_PATHS")
}

validate_backups() {
  local p
  [ -n "${SF_BACKUP_HOST:-}" ] || die "backups needs SF_BACKUP_HOST (the storage box's name or IP address)"
  [ -n "${SF_BACKUP_USER:-}" ] || die "backups needs SF_BACKUP_USER (the storage box user)"
  [[ $SF_BACKUP_HOST =~ ^[A-Za-z0-9.-]+$ ]] || { [[ $SF_BACKUP_HOST == *:* ]] && valid_ip_or_cidr "$SF_BACKUP_HOST" && [[ $SF_BACKUP_HOST != */* ]]; } ||
    die "invalid SF_BACKUP_HOST: $SF_BACKUP_HOST (a host name or an IP address)"
  [[ $SF_BACKUP_USER =~ ^[A-Za-z0-9._-]+$ ]] || die "invalid SF_BACKUP_USER: $SF_BACKUP_USER (letters, digits, . _ -)"
  valid_port "$SF_BACKUP_PORT" || die "invalid SF_BACKUP_PORT: $SF_BACKUP_PORT (1-65535)"
  [[ $SF_BACKUP_REPO =~ ^[A-Za-z0-9._/-]+$ && $SF_BACKUP_REPO != *..* ]] ||
    die "invalid SF_BACKUP_REPO: $SF_BACKUP_REPO (a path on the box: letters, digits, . _ - /)"
  for p in $SF_BACKUP_PATHS; do
    [[ $p =~ ^/[A-Za-z0-9._/@+-]*$ ]] || die "invalid SF_BACKUP_PATHS entry: $p (absolute paths separated by spaces)"
  done
}

backup_url() {
  local h=$SF_BACKUP_HOST
  [[ $h == *:* ]] && h="[$h]"
  echo "sftp://$SF_BACKUP_USER@$h:$SF_BACKUP_PORT/$SF_BACKUP_REPO"
}

plan_backups() {
  echo "install restic; repository $(backup_url), encrypted with a generated password (shown once)"
  echo "SSH key $BACKUP_KEY (generated once; add its public key to the box), root's SSH config untouched"
  echo "nightly at 02:30 (timer server-forge-backup): $BACKUP_FIXED${SF_BACKUP_PATHS:+ $SF_BACKUP_PATHS} (those that exist)"
  echo "PostgreSQL dumped to /var/backups/postgresql first when installed; keeps 7 daily, 4 weekly, 6 monthly"
}

# The script the timer runs. Every value is baked in; the password is read from the secrets file by restic itself.
backup_script() {
  local args="-i $BACKUP_KEY -o IdentitiesOnly=yes -o UserKnownHostsFile=$BACKUP_KEY.known_hosts"
  args+=" -o StrictHostKeyChecking=accept-new -o BatchMode=yes -o ConnectTimeout=20"
  cat <<SCRIPT
#!/bin/bash
# server-forge: nightly backup (server-forge-backup.timer). Rewritten by 'server-forge install'.
# Usage: server-forge-backup                 dump PostgreSQL, back up, apply retention
#        server-forge-backup init            create the repository when it does not exist
#        server-forge-backup restic ARGS...  any restic command on this repository (snapshots, restore, ...)
set -euo pipefail
export RESTIC_REPOSITORY=$(printf %q "$(backup_url)")
export RESTIC_PASSWORD_COMMAND=$(printf %q "sed -n 's/^BACKUP_PASSWORD=//p' $SECRETS")
r() { restic -o sftp.args=$(printf %q "$args") "\$@"; }
init() { r cat config >/dev/null 2>&1 || r init; }
case \${1:-} in
  restic) shift; r "\$@"; exit ;;
  init) init; exit ;;
  '') ;;
  *) echo "usage: server-forge-backup [init | restic ARGS...]" >&2; exit 2 ;;
esac
init
# PostgreSQL first: a failed dump fails the run, so no snapshot is taken without the databases.
if systemctl cat postgresql.service >/dev/null 2>&1; then
  install -d -m 700 /var/backups/postgresql
  (umask 077; cd / && runuser -u postgres -- pg_dumpall >/var/backups/postgresql/all.sql.tmp)
  mv /var/backups/postgresql/all.sql.tmp /var/backups/postgresql/all.sql
fi
paths=()
for p in $BACKUP_FIXED $(for p in $SF_BACKUP_PATHS; do printf '%q ' "$p"; done); do [ -e "\$p" ] && paths+=("\$p"); done
r backup "\${paths[@]}"
prune=()
[ "\$(date +%u)" != 7 ] || prune=(--prune) # unused data is removed on Sundays
r forget --keep-daily 7 --keep-weekly 4 --keep-monthly 6 "\${prune[@]}"
SCRIPT
}

backup_units() {
  put_file "$BACKUP_UNIT.service" <<UNIT
# server-forge: nightly backup. Removed by 'server-forge uninstall backups'.
[Unit]
Description=server-forge backup (restic)
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
ExecStart=$BACKUP_SCRIPT
UNIT
  # 02:30 (+ up to 15 min), before unattended-upgrades' 04:00 reboot; a run missed while down happens after boot.
  put_file "$BACKUP_UNIT.timer" <<UNIT
# server-forge: nightly backup. Removed by 'server-forge uninstall backups'.
[Unit]
Description=server-forge nightly backup

[Timer]
OnCalendar=*-*-* 02:30:00
RandomizedDelaySec=15min
Persistent=true

[Install]
WantedBy=timers.target
UNIT
}

apply_backups() {
  local pw
  pkg_installed restic || apt_get install restic
  install -d -m 700 /root/.ssh
  if [ ! -f "$BACKUP_KEY" ]; then
    ssh-keygen -q -t ed25519 -N '' -C "server-forge-backup@$(hostname)" -f "$BACKUP_KEY"
    ui_warn "Backup SSH key: add this public key to $SF_BACKUP_USER@$SF_BACKUP_HOST (storage box: ~/.ssh/authorized_keys):"
    ui_info "$(cat "$BACKUP_KEY.pub")"
  fi
  pw=$(secret_get BACKUP_PASSWORD || true)
  if [ -z "$pw" ]; then
    secret_set BACKUP_PASSWORD "$(gen_password)"
    ui_warn "Backup password (shown once, also in $SECRETS): $(secret_get BACKUP_PASSWORD)"
    ui_warn "Without it the backups cannot be read: keep a copy off this server."
  fi
  backup_script | put_file "$BACKUP_SCRIPT"
  chmod 700 "$BACKUP_SCRIPT"
  backup_units
  systemctl daemon-reload
  systemctl enable --now server-forge-backup.timer
  backup_first_connection
}

# restic hands the terminal to its ssh and, when ssh fails, does not take it back: the next prompt would get EIO.
# In a session of its own it has no terminal to take.
backup_init() { setsid -w "$BACKUP_SCRIPT" init </dev/null; }

# Creates the repository now when the box lets the key in. On a terminal, waits for the owner to add the key.
backup_first_connection() {
  backup_init && return 0
  if [ -n "${SF_INTERACTIVE:-}" ]; then
    ui_warn "Cannot reach the repository yet: add this public key to $SF_BACKUP_USER@$SF_BACKUP_HOST, then confirm:"
    ui_info "$(cat "$BACKUP_KEY.pub")"
    ui_confirm "Key added to the storage box?" && backup_init && return 0
  fi
  ui_warn "Backups: repository not reachable yet (key $BACKUP_KEY.pub not on the box?); the first backup run creates it."
}

# Seconds since the latest snapshot; fails when there is none.
backup_age() {
  local t latest=0 s
  for t in $("$BACKUP_SCRIPT" restic snapshots --json | grep -o '"time":"[^"]*"' | cut -d'"' -f4); do
    s=$(date -d "$t" +%s)
    [ "$s" -le "$latest" ] || latest=$s
  done
  [ "$latest" -gt 0 ] && echo $(($(date +%s) - latest))
}
backup_recent() { local a; a=$(backup_age) && [ "$a" -lt $((48 * 3600)) ]; }

doctor_backups() {
  doctor_check "backup timer enabled" systemctl is-enabled server-forge-backup.timer
  doctor_check "latest backup younger than 48 hours" backup_recent
}

# The key, BACKUP_PASSWORD and the remote repository stay: without the password no backup could be read.
uninstall_backups() {
  systemctl disable --now server-forge-backup.timer || true
  rm -f "$BACKUP_UNIT.timer" "$BACKUP_UNIT.service" "$BACKUP_SCRIPT"
  systemctl daemon-reload
  ui_info "backups: kept $BACKUP_KEY, BACKUP_PASSWORD in $SECRETS and the repository on $SF_BACKUP_HOST"
}
