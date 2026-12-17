#!/usr/bin/env bash
# node: PM2 for the admin on top of server-shell's Node (mise), its own systemd unit, skip without server-shell,
# doctor, uninstall. server-shell is a stub served through SF_SERVER_SHELL_URL that installs mise from its release
# and links a `node = "26"` config, as server-shell does.
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
make_answers
pty() { printf '%b' "$1" | timeout 600 script -qec "$2" /dev/null 2>&1; }
H=/home/alice
UNIT=/etc/systemd/system/pm2-alice.service
# as_alice CMD: CMD in alice's login shell, as the owner would type it after logging in.
as_alice() { runuser -l alice -c "$1"; }

# Stub server-shell: mise in ~/.local/bin, its config linked from server-shell's tree, Node installed, mise's shims
# on the login PATH (server-shell activates mise in its zshrc), and a CLI for doctor/uninstall.
cat > /var/tmp/ss-install.sh <<'STUB'
#!/bin/sh
set -eu
curl -fsSL https://mise.run | sh
mkdir -p "$HOME/.local/share/server-shell/profile" "$HOME/.config/mise"
printf '[tools]\nnode = "26"\n' > "$HOME/.local/share/server-shell/profile/mise.toml"
ln -sfn "$HOME/.local/share/server-shell/profile/mise.toml" "$HOME/.config/mise/config.toml"
(cd / && "$HOME/.local/bin/mise" install)
echo 'export PATH="$HOME/.local/share/mise/shims:$HOME/.local/bin:$PATH"' >> "$HOME/.profile"
cat > "$HOME/.local/bin/server-shell" <<'CLI'
#!/bin/sh
exit 0
CLI
chmod +x "$HOME/.local/bin/server-shell"
STUB
chmod 644 /var/tmp/ss-install.sh
export SF_SERVER_SHELL_URL=file:///var/tmp/ss-install.sh
{ apt-get update -q && apt-get install -y -q libatomic1; } >/dev/null 2>&1 # server-shell installs it with sudo for mise's Node

echo "node: needs server-shell"
check_out "server-shell missing refused" 'server-shell' inst node
check_not "server-shell missing exits non-zero" inst node
check_not "nothing recorded" test -e /var/lib/server-forge/state

echo "node: headless first install"
inst "admin-user server-shell node" >/var/tmp/run1 2>&1
check "exits 0" test $? = 0
check "SKIP node with the reason" grep -Eq 'SKIP.*node.*server-shell' /var/tmp/run1
check_not "node not recorded" grep -qx 'component node' /var/lib/server-forge/state
check_not "no unit" test -e "$UNIT"

echo "node: server-shell on a terminal (stub), then node headless"
# Answers: profile, components (from the config), admin user, pubkey, password (kept), confirm plan.
{ cat /root/answers.env; echo 'SF_COMPONENTS="admin-user server-shell"'; } > /var/tmp/s.env
pty '\n\n\n\n\n\n' "SF_UI=plain $SF install --config /var/tmp/s.env" >/var/tmp/run2
check "server-shell recorded" grep -qx 'component server-shell' /var/lib/server-forge/state
check "stub: node works for the admin" as_alice 'node --version'
conf_sum=$(sha256sum "$H/.local/share/server-shell/profile/mise.toml")
check "headless node exits 0" inst node
check "node recorded" grep -qx 'component node' /var/lib/server-forge/state

echo "node: PM2"
check "pm2 on the admin's PATH" as_alice 'pm2 --version'
check "server-shell's mise config unchanged" test "$(sha256sum "$H/.local/share/server-shell/profile/mise.toml")" = "$conf_sum"
check "config.toml still server-shell's link" test "$(readlink "$H/.config/mise/config.toml")" = "$H/.local/share/server-shell/profile/mise.toml"
check "conf.d file owned by the admin" test "$(stat -c %U "$H/.config/mise/conf.d/server-forge.toml")" = alice
check "unit enabled" systemctl is-enabled pm2-alice
check "unit active" systemctl is-active pm2-alice
check "pm2 ping answers" as_alice 'pm2 ping'
check "one Node only (no NodeSource)" test ! -e /usr/bin/node

echo "node: second run changes nothing"
unit_sum=$(sha256sum "$UNIT")
check "second install exits 0" inst node
check "unit unchanged" test "$(sha256sum "$UNIT")" = "$unit_sum"

echo "node: PM2 version change"
as_alice 'pm2 start /bin/sleep --name zz --interpreter none -- 1000' >/dev/null 2>&1 # running, not saved
pid=$(cat "$H/.pm2/pm2.pid")
pm2v=$(as_alice 'cd / && mise where npm:pm2')
as_alice "cd / && mise uninstall npm:pm2@${pm2v##*/}" >/dev/null 2>&1 # the daemon keeps the old PM2 in memory
check "install brings PM2 back" inst node
check "daemon restarted" test "$(cat "$H/.pm2/pm2.pid")" != "$pid"
check "unit active" systemctl is-active pm2-alice
check "unsaved app still runs" bash -c "runuser -l alice -c 'pm2 jlist' | grep -q '\"name\":\"zz\"'"
as_alice 'pm2 delete zz && pm2 save --force' >/dev/null 2>&1

echo "node: Node patch change"
cur=$(as_alice 'node --version' | tr -d v)
old=26.0.0; [ "$cur" != "$old" ] || old=26.1.0
as_alice "cd / && mise install node@$old && mise uninstall node@$cur" >/var/tmp/mise.out 2>&1
check "Node moved to another patch" test "$(as_alice 'node --version')" = "v$old"
check "unit restarts" systemctl restart pm2-alice
check "unit active after restart" systemctl is-active pm2-alice
check "pm2 ping after restart" as_alice 'pm2 ping'

echo "node: doctor"
check "doctor passes" "$SF" doctor
check_out "doctor checks the unit" 'PASS.*pm2-alice' "$SF" doctor
systemctl stop pm2-alice
check_not "doctor fails with the unit stopped" "$SF" doctor
check "unit starts again after doctor" systemctl start pm2-alice

echo "node: uninstall"
check "uninstall exits 0" "$SF" uninstall node
check_not "unit gone" test -e "$UNIT"
check_not "unit not active" systemctl is-active pm2-alice
check_not "conf.d file gone" test -e "$H/.config/mise/conf.d/server-forge.toml"
check "node still works for the admin" as_alice 'node --version'
check "server-shell's config untouched" test "$(sha256sum "$H/.local/share/server-shell/profile/mise.toml")" = "$conf_sum"
check_not "node left the state" grep -qx 'component node' /var/lib/server-forge/state
done_tests
