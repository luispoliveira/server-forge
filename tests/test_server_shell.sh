#!/usr/bin/env bash
# server-shell: skipped without a terminal, runs as the admin on a terminal, password shown first, update, doctor,
# uninstall. server-shell itself is a stub served through SF_SERVER_SHELL_URL.
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
make_answers
pty() { printf '%b' "$1" | timeout 120 script -qec "$2" /dev/null 2>&1; }

# Stub bootstrap: records how it was run and installs a stub CLI that records its commands.
SSLOG=/var/tmp/ss.log
touch "$SSLOG" && chmod 666 "$SSLOG"
cat > /var/tmp/ss-install.sh <<'STUB'
#!/bin/sh
set -eu
echo "stub server-shell running"
echo "install $* user=$(id -un) home=$HOME" >> /var/tmp/ss.log
# sudo needs a terminal to ask for the password: record whether there is one
if (exec </dev/tty) 2>/dev/null; then echo "tty=yes" >> /var/tmp/ss.log; else echo "tty=no" >> /var/tmp/ss.log; fi
mkdir -p "$HOME/.local/bin"
cat > "$HOME/.local/bin/server-shell" <<'CLI'
#!/bin/sh
echo "$1 user=$(id -un)" >> /var/tmp/ss.log
[ "$1" != uninstall ] || rm -f "$HOME/.local/bin/server-shell"
CLI
chmod +x "$HOME/.local/bin/server-shell"
STUB
chmod 644 /var/tmp/ss-install.sh
export SF_SERVER_SHELL_URL=file:///var/tmp/ss-install.sh
{ cat /root/answers.env; echo 'SF_COMPONENTS="admin-user server-shell"'; } > /var/tmp/s.env

echo "server-shell: validation"
{ cat /root/answers.env; echo 'SF_COMPONENTS="server-shell"'; } > /var/tmp/noadmin.env
check_out "missing admin refused" 'alice|admin' "$SF" install --yes --config /var/tmp/noadmin.env
check_not "missing admin exits non-zero" "$SF" install --yes --config /var/tmp/noadmin.env

echo "server-shell: skipped without a terminal"
check_out "plan shows the skip" 'server-shell: SKIP.*terminal' "$SF" plan --yes --config /var/tmp/s.env
SERVER_FORGE_REPO=/src bash /src/tools/install.sh install --yes --config /var/tmp/s.env >/var/tmp/run1 2>&1
check "headless install exits 0" test $? = 0
SF=/usr/local/sbin/server-forge
check "SKIP line with the reason" grep -Eq 'SKIP.*server-shell.*terminal' /var/tmp/run1
check "admin-user still applied" grep -qx 'component admin-user' /var/lib/server-forge/state
check_not "server-shell not recorded" grep -qx 'component server-shell' /var/lib/server-forge/state
check_not "stub not run" test -s "$SSLOG"
check "generated password shown at the end" grep -q 'Admin password' /var/tmp/run1

echo "server-shell: on a terminal"
rm -f /etc/server-forge/secrets # a fresh password, so it must be shown before server-shell
# Answers: profile, components (from the config), admin user, pubkey, password (empty: generate), confirm plan.
out=$(pty '\n\n\n\n\n\n' "SF_UI=plain $SF install --config /var/tmp/s.env")
pw=$(sed -n 's/^ADMIN_PASSWORD=//p' /etc/server-forge/secrets)
check "installer ran as the admin with profile server" grep -qx 'install --profile server user=alice home=/home/alice' "$SSLOG"
check "installer has a terminal (for sudo)" grep -qx 'tty=yes' "$SSLOG"
check "server-shell recorded" grep -qx 'component server-shell' /var/lib/server-forge/state
pw_line=$(grep -n "$pw" <<<"$out" | head -1 | cut -d: -f1)
stub_line=$(grep -n 'stub server-shell running' <<<"$out" | head -1 | cut -d: -f1)
check "password shown before server-shell runs" test -n "$pw_line" -a -n "$stub_line" -a "${pw_line:-0}" -lt "${stub_line:-0}"
check "password shown once" test "$(grep -c "$pw" <<<"$out")" = 1
check_not "password not in the log" grep -q "$pw" /var/log/server-forge.log

echo "server-shell: second install, update, doctor, uninstall"
: > "$SSLOG"
check "second install exits 0" "$SF" install --yes --config /var/tmp/s.env
check_not "second install neither reinstalls nor updates" test -s "$SSLOG"
check "update exits 0" "$SF" update
check "update runs server-shell update as the admin" grep -qx 'update user=alice' "$SSLOG"
check_not "update does not rerun the installer" grep -q '^install' "$SSLOG"
check "doctor passes" "$SF" doctor
check "doctor runs server-shell doctor as the admin" grep -qx 'doctor user=alice' "$SSLOG"
check "uninstall exits 0" "$SF" uninstall server-shell
check "uninstall runs server-shell uninstall as the admin" grep -qx 'uninstall user=alice' "$SSLOG"
check_not "server-shell left the state" grep -qx 'component server-shell' /var/lib/server-forge/state
done_tests
