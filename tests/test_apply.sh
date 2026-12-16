#!/usr/bin/env bash
# Headless minimal install: every component, idempotence, secrets, doctor and drift, protected uninstall, validation.
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
make_answers

echo "validation stops before any change"
for bad in 'SF_TIMEZONE=Mars/Olympus' 'SF_SSH_PORT=70000' 'SF_SSH_PORT=abc' 'SF_UFW_ALLOW="80/tcp http"' 'SF_ADMIN_PUBKEY="not a key"' 'SF_ADMIN_USER=root' 'SF_ADMIN_USER=Bad!'; do
  { cat /root/answers.env; echo "$bad"; } > /var/tmp/bad.env
  check_not "refused: $bad" "$SF" install --yes --config /var/tmp/bad.env
done
check_not "no state after refused runs" test -e /var/lib/server-forge/state
check_not "ufw not installed after refused runs" command -v ufw

echo "install (through the bootstrap, so update can pull)"
SERVER_FORGE_REPO=/src bash /src/tools/install.sh install --yes --config /root/answers.env >/var/tmp/run1 2>&1; rc=$?
SF=/usr/local/sbin/server-forge
check "install exits 0" test "$rc" = 0
[ "$rc" = 0 ] || tail -30 /var/tmp/run1
check "packages installed" dpkg -s jq chrony curl git
check "hostname set" test "$(hostname)" = forge-test
check "timezone set" test "$(timedatectl show -p Timezone --value)" = Europe/Lisbon
chrony_skipped() { [ "$(systemctl show -p ConditionResult --value chrony)" = no ]; }  # 26.04 skips chrony in containers
check "chrony enabled" systemctl is-enabled chrony
if chrony_skipped; then check_out "doctor skips time sync in a container" 'SKIP.*time sync' "$SF" doctor
else check "chrony active" systemctl is-active chrony; fi
check "admin exists" id alice
check "admin in sudo" bash -c 'id -nG alice | grep -qw sudo'
check "no NOPASSWD rule" bash -c '! grep -rqs NOPASSWD /etc/sudoers.d'
check "admin key present" grep -qF "$(cat /root/testkey.pub)" /home/alice/.ssh/authorized_keys
check "authorized_keys 0600" test "$(stat -c %a /home/alice/.ssh/authorized_keys)" = 600
check "ssh dir 0700" test "$(stat -c %a /home/alice/.ssh)" = 700
check "authorized_keys owned by admin" test "$(stat -c %U /home/alice/.ssh/authorized_keys)" = alice
check "ufw active" bash -c 'ufw status | grep -q "Status: active"'
check "ufw allows 2222" bash -c 'ufw status | grep -Eq "^2222/tcp +ALLOW"'
check "ufw old port 22 rule deleted" bash -c '! ufw status | grep -Eq "^22/tcp +ALLOW"'
check "sshd port 2222" bash -c 'sshd -T | grep -qx "port 2222"'
check "root login off" bash -c 'sshd -T | grep -qx "permitrootlogin no"'
check "password auth off" bash -c 'sshd -T | grep -qx "passwordauthentication no"'
check "no pinned kex" bash -c '! grep -Eqi "^(KexAlgorithms|Ciphers|MACs)" /etc/ssh/sshd_config.d/00-server-forge.conf'
check "listening on 2222" bash -c 'ss -tln | grep -q ":2222 "'
check_not "not listening on 22" bash -c 'ss -tln | grep -q ":22 "'
check "key login works on 2222" ssh -i /root/testkey -p 2222 -o StrictHostKeyChecking=no -o BatchMode=yes alice@127.0.0.1 true
check_not "root login refused" ssh -i /root/testkey -p 2222 -o StrictHostKeyChecking=no -o BatchMode=yes root@127.0.0.1 true

echo "secrets"
check "secrets mode 0600" test "$(stat -c %a /etc/server-forge/secrets)" = 600
check "secrets has admin password" grep -Eq '^ADMIN_PASSWORD=[A-Za-z0-9]{24}$' /etc/server-forge/secrets
check_not "answers file has no password" grep -qi password /etc/server-forge/answers.env
check "answers mode 0600" test "$(stat -c %a /etc/server-forge/answers.env)" = 600
pw=$(sed -n 's/^ADMIN_PASSWORD=//p' /etc/server-forge/secrets)
check "generated password printed once" test "$(grep -c "$pw" /var/tmp/run1)" = 1
check "admin password works for sudo" su alice -c "printf '%s\n' '$pw' | sudo -S -k true"

echo "list"
for c in base admin-user ufw ssh; do check_out "$c listed installed" "^$c +installed" "$SF" list; done

echo "idempotence"
ufw status numbered > /var/tmp/ufw1; cp /home/alice/.ssh/authorized_keys /var/tmp/ak1; cp /var/lib/server-forge/state /var/tmp/state1; cp /etc/shadow /var/tmp/shadow1
"$SF" install --yes --config /root/answers.env >/var/tmp/run2 2>&1
check "second run exits 0" test $? = 0
check "ufw rules unchanged" bash -c 'ufw status numbered | diff -q - /var/tmp/ufw1'
check "authorized_keys unchanged" diff -q /home/alice/.ssh/authorized_keys /var/tmp/ak1
check "state unchanged" diff -q /var/lib/server-forge/state /var/tmp/state1
check "password unchanged" diff -q /etc/shadow /var/tmp/shadow1
check "secret kept" grep -q "^ADMIN_PASSWORD=$pw$" /etc/server-forge/secrets
check_not "kept password not printed again" grep -q "$pw" /var/tmp/run2

echo "doctor"
check "doctor passes" "$SF" doctor
printf 'PermitRootLogin yes\n' > /etc/ssh/sshd_config.d/0-drift.conf; systemctl reload ssh 2>/dev/null || true
check_out "doctor flags root login" 'FAIL.*[Rr]oot login' "$SF" doctor
check_not "doctor exits non-zero on drift" "$SF" doctor
rm /etc/ssh/sshd_config.d/0-drift.conf
if ! chrony_skipped; then
  systemctl stop chrony
  check_out "doctor flags time sync" 'FAIL.*time sync' "$SF" doctor
  systemctl start chrony
fi
ufw --force disable >/dev/null
check_out "doctor flags firewall" 'FAIL.*firewall' "$SF" doctor
ufw --force enable >/dev/null
check "doctor passes again" "$SF" doctor

echo "update"
check "update exits 0" "$SF" update
check "doctor passes after update" "$SF" doctor
git -C /src -c user.name=t -c user.email=t@t commit -q --allow-empty -m bump
mkdir -p /src/docs && echo upstream > /src/docs/blocker && git -C /src add docs/blocker && git -C /src -c user.name=t -c user.email=t@t commit -qm blocker
mkdir -p /opt/server-forge/docs && echo local > /opt/server-forge/docs/blocker
cp /var/lib/server-forge/state /var/tmp/state2
check_not "update fails when the pull is blocked" "$SF" update
check "state unchanged after failed update" diff -q /var/lib/server-forge/state /var/tmp/state2

echo "uninstall never reopens access"
for c in ssh ufw admin-user base; do check_not "uninstall $c refused" "$SF" uninstall "$c"; done
check_out "uninstall all keeps protected" 'protected' "$SF" uninstall
check "drop-in still there" test -f /etc/ssh/sshd_config.d/00-server-forge.conf
check "root login still off" bash -c 'sshd -T | grep -qx "permitrootlogin no"'
check "ufw still active" bash -c 'ufw status | grep -q "Status: active"'
done_tests
