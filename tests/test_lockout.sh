#!/usr/bin/env bash
# Lockout guards: no keys, firewall without the new port, invalid sshd config, login check "no".
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
make_answers
grep -v SF_ADMIN_PUBKEY /root/answers.env > /root/nokey.env

echo "no key anywhere"
rm -f /root/.ssh/authorized_keys
check_not "install refused without keys" "$SF" install --yes --config /root/nokey.env
check_not "no drop-in written" test -e /etc/ssh/sshd_config.d/00-server-forge.conf

echo "keys copied from root"
mkdir -p /root/.ssh && cp /root/testkey.pub /root/.ssh/authorized_keys
{ cat /root/nokey.env; echo 'SF_COMPONENTS="base admin-user"'; } > /var/tmp/admin.env
check "admin from root keys" "$SF" install --yes --config /var/tmp/admin.env
check "root key copied" grep -qF "$(cat /root/testkey.pub)" /home/alice/.ssh/authorized_keys

echo "firewall active without the new port"
apt-get update -qq >/dev/null; apt-get install -y -qq ufw >/dev/null; ufw allow 22/tcp >/dev/null; ufw --force enable >/dev/null
{ cat /root/answers.env; echo 'SF_COMPONENTS="base admin-user ssh"'; } > /var/tmp/ssh.env
check_out "ssh refused, names the port" '2222' "$SF" install --yes --config /var/tmp/ssh.env
check_not "no drop-in written" test -e /etc/ssh/sshd_config.d/00-server-forge.conf
ufw --force disable >/dev/null

echo "sshd -t failure"
printf 'Bogus yes\n' > /etc/ssh/sshd_config.d/zz-broken.conf
check_not "ssh fails on invalid config" "$SF" install --yes --config /var/tmp/ssh.env
check_not "drop-in removed" test -e /etc/ssh/sshd_config.d/00-server-forge.conf
rm /etc/ssh/sshd_config.d/zz-broken.conf

echo "login check: no"
# Enter keeps each default (profile, components, hostname, timezone, user, pubkey, port; the secret exists so no password), then y to the plan, n to the login check.
out=$(printf '\n\n\n\n\n\n\ny\nn\n' | SF_UI=plain timeout 300 script -qec "$SF install --config /var/tmp/ssh.env" /dev/null 2>&1)
grep -q 'ssh -p 2222 alice@' <<<"$out" && pass "login command shown" || fail "login command shown"
check_not "drop-in rolled back" test -e /etc/ssh/sshd_config.d/00-server-forge.conf
check "listening on 22 again" bash -c 'ss -tln | grep -q ":22 "'
check_not "ssh not recorded" grep -qx 'component ssh' /var/lib/server-forge/state
done_tests
