#!/usr/bin/env bash
# tailscale: repo with a pinned key, join with an auth key never stored, close/reopen public SSH, uninstall guard.
# No test can join a real tailnet: a stub `tailscale` CLI in /usr/local/sbin (before /usr/bin) stands in for the
# client; the package and tailscaled are real.
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
make_answers

ST=/var/lib/server-forge/state
SRC=/etc/apt/sources.list.d/tailscale.sources
KEYRING=/etc/apt/keyrings/tailscale.gpg
KEY=tskey-auth-TEST
pty() { printf '%b' "$1" | SF_UI=plain timeout 300 script -qec "$2" /dev/null 2>&1; }
added() { ufw show added | grep -qxF "ufw allow $1"; }
tsrule() { echo "in on tailscale0 to any port $1 proto tcp"; }

cat > /usr/local/sbin/tailscale <<'STUB'
#!/bin/sh
S=/var/tmp/ts-backend
case "$1" in
  status) st=$(cat "$S" 2>/dev/null || echo NeedsLogin)
    [ "${2:-}" = --json ] && printf '{\n  "BackendState": "%s"\n}\n' "$st"
    [ "$st" = Running ] ;;
  up) echo "$*" >> /var/tmp/ts-up.log
    for a in "$@"; do case $a in --auth-key=file:*) f=${a#--auth-key=file:}; echo "$f" > /var/tmp/ts-keyfile; cat "$f" > /var/tmp/ts-keyseen ;; esac; done
    echo Running > "$S" ;;
  ip) echo 100.64.0.10 ;;
  logout) echo logout >> /var/tmp/ts-up.log; echo NeedsLogin > "$S" ;;
  *) exit 1 ;;
esac
STUB
chmod 755 /usr/local/sbin/tailscale

echo "tailscale: validation"
check_not "invalid close answer refused" inst "admin-user ufw ssh tailscale" "SF_TAILSCALE_AUTHKEY=$KEY" "SF_TAILSCALE_CLOSE_SSH=maybe"
check_out "missing key names SF_TAILSCALE_AUTHKEY" 'SF_TAILSCALE_AUTHKEY' inst "admin-user ufw ssh tailscale"
check_not "missing key exits non-zero" inst "admin-user ufw ssh tailscale"
check_out "close without ufw refused, names ufw" 'ufw' inst "admin-user ssh tailscale" "SF_TAILSCALE_AUTHKEY=$KEY" "SF_TAILSCALE_CLOSE_SSH=yes"
check_not "nothing installed" installed tailscale
check_not "no source written" test -e "$SRC"

echo "tailscale: key mismatch"
apply_bad_key() { TAILSCALE_KEY_SHA256=0000 bash -c "set -euo pipefail; . /src/lib/common.sh; . /src/lib/ui.sh; exec 3>&1; . /src/components/tailscale.sh; SF_TAILSCALE_CLOSE_SSH=no SF_TAILSCALE_AUTHKEY=$KEY apply_tailscale"; }
check_out "mismatch names the key" 'key' apply_bad_key
check_not "mismatch fails" apply_bad_key
check_not "no source left after mismatch" test -e "$SRC"

echo "tailscale: plan"
{ cat /root/answers.env; echo 'SF_COMPONENTS="tailscale"'; echo "SF_TAILSCALE_AUTHKEY=$KEY"; } > /var/tmp/pl.env
check_out "plan names the join" 'join' "$SF" plan --yes --config /var/tmp/pl.env
check_not "plan writes no source" test -e "$SRC"

echo "tailscale: install and join"
{ cat /root/answers.env; echo 'SF_COMPONENTS="admin-user ufw ssh tailscale"'; } > /var/tmp/ts.env
# From the environment, as on a headless server; never in a file server-forge reads or writes.
check "install exits 0" env SF_TAILSCALE_AUTHKEY=$KEY "$SF" install --yes --config /var/tmp/ts.env
check "package installed" installed tailscale
check "tailscaled active" systemctl is-active tailscaled
check "source written" test -s "$SRC"
check "one join" test "$(grep -c '^up ' /var/tmp/ts-up.log)" = 1
check "join names the host" grep -q -- '--hostname=' /var/tmp/ts-up.log
check "key passed through a file" grep -qx "$KEY" /var/tmp/ts-keyseen
check_not "key file removed" test -e "$(cat /var/tmp/ts-keyfile)"
check_not "key not on the command line" grep -qF "$KEY" /var/tmp/ts-up.log
check_not "key not in answers" grep -qF "$KEY" /etc/server-forge/answers.env
check_not "key not in secrets" grep -qsF "$KEY" /etc/server-forge/secrets
check_not "key not in the log" grep -qF "$KEY" /var/log/server-forge.log
check "public ssh still open" added 2222/tcp

echo "tailscale: second run"
before=$(ufw status numbered)
check "second run without key exits 0" inst "admin-user ufw ssh tailscale"
check "still one join" test "$(grep -c '^up ' /var/tmp/ts-up.log)" = 1
check "same firewall" test "$before" = "$(ufw status numbered)"
check "doctor passes" "$SF" doctor
check_out "doctor shows the tailnet IP" 'INFO.*100\.64\.0\.10' "$SF" doctor
systemctl stop tailscaled
check_out "doctor fails with tailscaled stopped" 'FAIL.*tailscaled' "$SF" doctor
systemctl start tailscaled
check "key in --config: run exits 0" inst "admin-user ufw ssh tailscale" "SF_TAILSCALE_AUTHKEY=tskey-auth-CONFIG"
check_not "key from --config not saved" grep -qF tskey-auth-CONFIG /etc/server-forge/answers.env

echo "tailscale: close refused without a terminal"
check_out "close with --yes refused, names the terminal" 'terminal' inst "admin-user ufw ssh tailscale" "SF_TAILSCALE_CLOSE_SSH=yes"
check "public ssh untouched" added 2222/tcp
check_not "not private" grep -qx ssh-private "$ST"

# Enter keeps profile, components, admin user, admin key, ufw ports, ssh port, the close answer; y applies the plan.
{ cat /root/answers.env; echo 'SF_COMPONENTS="admin-user ufw ssh tailscale"'; echo SF_TAILSCALE_CLOSE_SSH=yes; } > /var/tmp/close.env

echo "tailscale: close, login not confirmed"
out=$(pty '\n\n\n\n\n\n\ny\nn\n' "$SF install --config /var/tmp/close.env")
grep -q 'ssh -p 2222 alice@100.64.0.10' <<<"$out" && pass "tailnet login command shown" || fail "tailnet login command shown"
check "public ssh still open" added 2222/tcp
check_not "no tailscale0 rule left" added "$(tsrule 2222)"
check_not "not private" grep -qx ssh-private "$ST"

echo "tailscale: close, login confirmed"
pty '\n\n\n\n\n\n\ny\ny\n' "$SF install --config /var/tmp/close.env" >/dev/null
check "ssh on tailscale0" added "$(tsrule 2222)"
check_not "public ssh closed" added 2222/tcp
check "state records the close" grep -qx ssh-private "$ST"

echo "tailscale: closed stays closed"
# What update runs after its git pull (the test tree has no upstream to pull from).
check "update exits 0" env SF_UPDATE=1 SF_ONLY="admin-user ufw ssh tailscale" "$SF" install --yes
check_not "update did not reopen" added 2222/tcp
check "doctor passes while closed" "$SF" doctor
ufw allow 2222/tcp >/dev/null
check_out "doctor fails on a public rule" 'FAIL.*public' "$SF" doctor
ufw delete allow 2222/tcp >/dev/null
ufw allow 2222 >/dev/null
check_out "doctor fails on a public rule without proto" 'FAIL.*public' "$SF" doctor
ufw delete allow 2222 >/dev/null

echo "tailscale: port change while closed"
# Enter x5, 2200 for the port, Enter for close, y to the plan, y to the ssh login check.
out=$(pty '\n\n\n\n\n2200\n\ny\ny\n' "$SF install --config /var/tmp/close.env")
grep -q 'ssh -p 2200 alice@100.64.0.10' <<<"$out" && pass "login check on the tailnet IP" || fail "login check on the tailnet IP"
check "2200 on tailscale0" added "$(tsrule 2200)"
check_not "no 2222 tailscale0 rule" added "$(tsrule 2222)"
check_not "no public 2200" added 2200/tcp
check_not "no public 2222" added 2222/tcp
check "sshd on 2200" bash -c 'ss -tln | grep -q ":2200 "'

echo "tailscale: uninstall refused while closed"
check_out "uninstall names the reopen answer" 'SF_TAILSCALE_CLOSE_SSH=no' "$SF" uninstall tailscale
check_not "uninstall exits non-zero" "$SF" uninstall tailscale
check "package kept" installed tailscale
check "component kept" grep -qx 'component tailscale' "$ST"
check_out "uninstall without a name refused too" 'SF_TAILSCALE_CLOSE_SSH=no' "$SF" uninstall
check "component still kept" grep -qx 'component tailscale' "$ST"

echo "tailscale: reopen with the node logged out (expired key), no auth key"
echo NeedsLogin > /var/tmp/ts-backend
ups=$(grep -c '^up ' /var/tmp/ts-up.log)
check "reopen exits 0" inst "admin-user ufw ssh tailscale" SF_SSH_PORT=2200 SF_TAILSCALE_CLOSE_SSH=no
check "no join without a key" test "$(grep -c '^up ' /var/tmp/ts-up.log)" = "$ups"
check "public 2200 back" added 2200/tcp
check_not "no tailscale0 rule" added "$(tsrule 2200)"
check_not "not private" grep -qx ssh-private "$ST"

echo "tailscale: uninstall"
check "uninstall exits 0" "$SF" uninstall tailscale
check_not "package purged" installed tailscale
check_not "source removed" test -e "$SRC"
check_not "key removed" test -e "$KEYRING"
check "logged out" grep -qx logout /var/tmp/ts-up.log
check "public ssh kept" added 2200/tcp
check_not "component removed" grep -qx 'component tailscale' "$ST"
done_tests
