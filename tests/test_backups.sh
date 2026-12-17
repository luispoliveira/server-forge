#!/usr/bin/env bash
# backups: restic to an SFTP box with a key of its own, password shown once, init on a terminal or on the first run,
# paths, PostgreSQL dump, timer, retention, doctor, uninstall. The box is a second sshd on localhost (user box).
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
make_answers
KEY=/root/.ssh/server-forge-backup
BOX=/home/box
BAK=/usr/local/sbin/server-forge-backup
B=(SF_BACKUP_HOST=127.0.0.1 SF_BACKUP_USER=box SF_BACKUP_PORT=2323)
# snaps: number of snapshots in the repository
snaps() { "$BAK" restic snapshots --json | grep -o '"short_id"' | wc -l; }

# Fixture: the "storage box", a second sshd on 127.0.0.1:2323 that only lets box in, by key, with SFTP.
useradd -m -s /bin/bash box && usermod -p '*' box # '*': no password, but not locked (sshd refuses locked users)
install -d -m 700 -o box -g box "$BOX/.ssh"
install -m 600 -o box -g box /dev/null "$BOX/.ssh/authorized_keys"
mkdir -p /etc/ssh/box /run/sshd
ssh-keygen -q -t ed25519 -N '' -f /etc/ssh/box/host
cat > /etc/ssh/box/sshd_config <<'CFG'
Port 2323
ListenAddress 127.0.0.1
HostKey /etc/ssh/box/host
PidFile /run/sshd-box.pid
PasswordAuthentication no
KbdInteractiveAuthentication no
AllowUsers box
Subsystem sftp internal-sftp
CFG
# OpenSSH 9.8+ shuts out an address after failed logins, and the tests fail some on purpose.
! /usr/sbin/sshd -t -f /etc/ssh/box/sshd_config -o PerSourcePenalties=no 2>/dev/null || echo 'PerSourcePenalties no' >> /etc/ssh/box/sshd_config
/usr/sbin/sshd -f /etc/ssh/box/sshd_config
authorize() { cat "$KEY.pub" >> "$BOX/.ssh/authorized_keys"; }
# root's own SSH files, which backups must not touch
install -d -m 700 /root/.ssh
printf 'Host example\n  User nobody\n' > /root/.ssh/config
printf 'example.org ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl\n' > /root/.ssh/known_hosts
ssh_sum=$(cat /root/.ssh/config /root/.ssh/known_hosts | sha256sum)

echo "backups: answers"
check_out "missing host refused" 'SF_BACKUP_HOST' inst backups SF_BACKUP_USER=box
check_not "missing host exits non-zero" inst backups SF_BACKUP_USER=box
check_not "missing user exits non-zero" inst backups SF_BACKUP_HOST=127.0.0.1
check_out "relative extra path refused" 'SF_BACKUP_PATHS' inst backups "${B[@]}" SF_BACKUP_PATHS=srv/data
check_not "bad port refused" inst backups SF_BACKUP_HOST=127.0.0.1 SF_BACKUP_USER=box SF_BACKUP_PORT=0
check_not "nothing changed: no state" test -e /var/lib/server-forge/state
check_not "nothing changed: no key" test -e "$KEY"
check_not "nothing changed: restic not installed" installed restic
{ cat /root/answers.env; echo 'SF_COMPONENTS="backups"'; printf '%s\n' "${B[@]}"; } > /var/tmp/b.env
check_out "plan shows the defaults" 'sftp://box@127.0.0.1:2323/server-forge/forge-test' "$SF" plan --yes --config /var/tmp/b.env

echo "backups: on a terminal, the box reachable once the key is added"
# Answers: profile, components (from the config), host, user, port, repo, paths, confirm plan; then, playing the
# owner, once the first connection was tried (its host key recorded), adds the key to the box and answers "key added".
out=$({ printf '\n\n\n\n\n\n\n\n'
  for _ in $(seq 600); do [ -s "$KEY.known_hosts" ] && break; sleep 0.2; done; sleep 2; authorize; printf '\n'
} | timeout 300 script -qec "SF_UI=plain $SF install --config /var/tmp/b.env" /dev/null 2>&1)
pw=$(sed -n 's/^BACKUP_PASSWORD=//p' /etc/server-forge/secrets)
check "backups recorded" grep -qx 'component backups' /var/lib/server-forge/state
check "repository on the box" test -f "$BOX/server-forge/forge-test/config"
check "public key printed" grep -qF "$(cut -d' ' -f2 "$KEY.pub")" <<<"$out"
check "asked to add the key" grep -qi 'add.*key' <<<"$out"
check "password generated" test -n "$pw"
check "password printed once" test "$(grep -c -- "$pw" <<<"$out")" = 1
check "password warning: keep it off the server" grep -qi 'off this server' <<<"$out"
key_sum=$(sha256sum "$KEY" "$KEY.pub")
check "key is ed25519" grep -q '^ssh-ed25519 ' "$KEY.pub"

echo "backups: second run"
out2=$(inst backups "${B[@]}" 2>&1)
check "second install exits 0" test $? = 0
check "key unchanged" test "$(sha256sum "$KEY" "$KEY.pub")" = "$key_sum"
check "root's ssh config and known_hosts unchanged" test "$(cat /root/.ssh/config /root/.ssh/known_hosts | sha256sum)" = "$ssh_sum"
check "password unchanged" test "$(sed -n 's/^BACKUP_PASSWORD=//p' /etc/server-forge/secrets)" = "$pw"
check_not "password not printed again" grep -qF -- "$pw" <<<"$out2"
check_not "password not in the log" grep -qF -- "$pw" /var/log/server-forge.log
check_not "password not in the answers" grep -qF -- "$pw" /etc/server-forge/answers.env
check_not "password not in a unit or the script" grep -qF -- "$pw" /etc/systemd/system/server-forge-backup.service /etc/systemd/system/server-forge-backup.timer "$BAK"
check "script is root's, 0700" test "$(stat -c '%U %a' "$BAK")" = "root 700"

echo "backups: paths and PostgreSQL"
mkdir -p /srv/data && echo marker-file > /srv/data/f
check "postgresql with database app" inst "postgresql backups" "${B[@]}" SF_BACKUP_PATHS=/srv/data SF_POSTGRES_DB=app
(cd / && runuser -u postgres -- psql -X -q -d app -c "create table t (v text); insert into t values ('marker-row')")
check "backup run exits 0" "$BAK"
paths=$("$BAK" restic snapshots latest --json)
for p in /etc /home /root /opt /var/backups /srv/data; do
  check "snapshot has $p" grep -q "\"$p\"" <<<"$paths"
done
check_not "missing /var/www left out" grep -q '"/var/www"' <<<"$paths"
check "dump is 0600" test "$(stat -c %a /var/backups/postgresql/all.sql)" = 600
check "app's data in the snapshot" bash -c "$BAK restic dump latest /var/backups/postgresql/all.sql | grep -q marker-row"
check "extra path in the snapshot" bash -c "$BAK restic dump latest /srv/data/f | grep -q marker-file"
check "plain restic restores it" bash -c "export RESTIC_PASSWORD_COMMAND=\"sed -n 's/^BACKUP_PASSWORD=//p' /etc/server-forge/secrets\";
  restic -r sftp://box@127.0.0.1:2323/server-forge/forge-test \
    -o sftp.args='-i $KEY -o IdentitiesOnly=yes -o UserKnownHostsFile=$KEY.known_hosts' \
    restore latest --target /var/tmp/restore --include /srv/data && grep -q marker-file /var/tmp/restore/srv/data/f"

check "dump restores with psql" bash -c "$BAK restic dump latest /var/backups/postgresql/all.sql > /var/tmp/all.sql && chmod 644 /var/tmp/all.sql &&
  cd / && runuser -u postgres -- psql -X -q -c 'drop database app' && runuser -u postgres -- psql -X -q -f /var/tmp/all.sql >/dev/null 2>&1;
  runuser -u postgres -- psql -X -tA -d app -c 'select v from t' | grep -qx marker-row"

echo "backups: failed dump, no snapshot"
n=$(snaps)
systemctl stop postgresql
check_not "run fails with PostgreSQL down" "$BAK"
check "no new snapshot" test "$(snaps)" = "$n"
systemctl start postgresql

echo "backups: timer"
check "timer enabled" systemctl is-enabled server-forge-backup.timer
check "timer active" systemctl is-active server-forge-backup.timer
next=$(date -d "$(systemctl show server-forge-backup.timer -p NextElapseUSecRealtime --value)" +%H%M)
check "next run at 02:30-02:45 ($next)" test "$next" -ge 0230 -a "$next" -le 0245
check "service runs the script" bash -c "systemctl start server-forge-backup.service && test \$($BAK restic snapshots --json | grep -o short_id | wc -l) -gt $n"

echo "backups: retention"
"$BAK" restic forget --keep-last 1 --prune >/dev/null
for d in 1 2 3 4 5 6 7 8; do
  # shellcheck disable=SC2046
  "$BAK" restic backup -q --time "$(date -d "-$d day" '+%F 12:00:00')" $(for p in /etc /home /root /var/www /opt /var/backups /srv/data; do [ -e "$p" ] && echo "$p"; done) >/dev/null
done
check "9 days of snapshots before the run" test "$(snaps)" = 9
out=$("$BAK" 2>&1)
check "7 daily snapshots kept" test "$(grep -c 'daily snapshot' <<<"$out")" = 7
check "older snapshots removed" test "$(snaps)" -lt 10

echo "backups: doctor"
check "doctor passes" "$SF" doctor
# shellcheck disable=SC2046
"$BAK" restic forget $("$BAK" restic snapshots --json | grep -o '"short_id":"[^"]*"' | cut -d'"' -f4) >/dev/null
"$BAK" restic backup -q --time "$(date -d '-3 day' '+%F %T')" /srv/data >/dev/null
check_out "3-day-old backup fails doctor" 'FAIL.*backup' "$SF" doctor
"$BAK" restic forget latest >/dev/null
check_out "no snapshot fails doctor" 'FAIL.*backup' "$SF" doctor

echo "backups: headless, key not on the box yet"
mv "$BOX/.ssh/authorized_keys" /var/tmp/ak
install -m 600 -o box -g box /dev/null "$BOX/.ssh/authorized_keys"
out=$(inst backups "${B[@]}" SF_BACKUP_REPO=server-forge/headless 2>&1)
check "headless install exits 0" test $? = 0
check "warns about the first run" grep -qi 'first backup' <<<"$out"
check_not "no repository yet" test -e "$BOX/server-forge/headless/config"
mv /var/tmp/ak "$BOX/.ssh/authorized_keys"
check "first run after the key is added" "$BAK"
check "first run created the repository" test -f "$BOX/server-forge/headless/config"
check "and a snapshot" test "$(snaps)" = 1

echo "backups: uninstall"
check_out "uninstall says what it keeps" 'kept.*server-forge-backup.*BACKUP_PASSWORD' "$SF" uninstall backups
check_not "timer gone" test -e /etc/systemd/system/server-forge-backup.timer
check_not "service gone" test -e /etc/systemd/system/server-forge-backup.service
check_not "script gone" test -e "$BAK"
check "key kept" test -f "$KEY"
check "password kept" grep -q '^BACKUP_PASSWORD=' /etc/server-forge/secrets
check "repository kept" test -f "$BOX/server-forge/headless/config"
check_not "backups left the state" grep -qx 'component backups' /var/lib/server-forge/state
done_tests
