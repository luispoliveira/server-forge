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

echo "public SSH closed (ssh-private)"
ST=/var/lib/server-forge/state
TS="in on tailscale0 to any port 2222 proto tcp"
{ cat /root/answers.env; echo 'SF_COMPONENTS="ufw ssh"'; } > /var/tmp/priv.env
check "ufw and ssh install" "$SF" install --yes --config /var/tmp/priv.env
# What tailscale does after a confirmed tailnet login: public rule gone, the fact recorded.
ufw delete allow 2222/tcp >/dev/null; sed -i '\|^ufw-rule 2222/tcp$|d' "$ST"; echo ssh-private >> "$ST"
check "install again while private" "$SF" install --yes --config /var/tmp/priv.env
check "ssh allowed on tailscale0" bash -c "ufw show added | grep -qxF 'ufw allow $TS'"
check "tailscale0 rule recorded" grep -qxF "ufw-rule $TS" "$ST"
check_not "public ssh not reopened" bash -c "ufw show added | grep -qxF 'ufw allow 2222/tcp'"
out=$("$SF" doctor 2>&1)
grep -Eq 'PASS.*2222/tcp on tailscale0' <<<"$out" && pass "doctor checks ssh on tailscale0" || fail "doctor checks ssh on tailscale0"
grep -Eq 'FAIL.*(firewall|SSH)' <<<"$out" && fail "no firewall/ssh FAIL in doctor" || pass "no firewall/ssh FAIL in doctor"
done_tests
