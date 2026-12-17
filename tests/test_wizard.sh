#!/usr/bin/env bash
# Wizard: gum fallback, plain wizard through a pty, saved defaults, secrets.
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
make_answers
# Runs CMD in a pty fed by INPUT. script never sends EOF to the pty, so a missing answer would hang: timeout guards it.
pty() { printf '%b' "$1" | timeout 120 script -qec "$2" /dev/null 2>&1; }
# Full plain-wizard answers: profile, components, hostname, timezone, user, pubkey, password, extra ports, ssh port,
# crowdsec allowlist, reboot yes/no, reboot time, then NO to the plan.
ALL_DEFAULTS='\n\n\n\n\n\n\n\n\n\n\n\nn\n'

echo "gum fallback"
check_out "unreachable gum falls back to plain" 'plain prompts' pty "$ALL_DEFAULTS" "SF_GUM_URL=http://127.0.0.1:9/gum.tgz $SF install --config /root/answers.env"
check_not "no gum cached after failed download" test -e /src/.cache/gum
echo 'not gum' > /var/tmp/fake.tgz
check_out "checksum mismatch falls back" 'plain prompts' pty "$ALL_DEFAULTS" "SF_GUM_URL=file:///var/tmp/fake.tgz $SF install --config /root/answers.env"
check_not "mismatched archive deleted" test -e /src/.cache/gum.tgz

echo "gum download (network)"
check_out "pinned gum downloads and verifies" '^gum$' bash -c 'SF_ROOT=/var/tmp/sfroot; mkdir -p "$SF_ROOT"; . /src/lib/common.sh; . /src/lib/ui.sh; exec 3>&1; ui_init; echo "$UI"'
check "cached gum runs" /var/tmp/sfroot/.cache/gum --version

echo "plain wizard"
mkdir -p /etc/server-forge && printf 'SF_SSH_PORT=2200\n' > /etc/server-forge/answers.env
# Answers: profile, components (defaults), hostname, timezone (default), admin user, pubkey, password (empty → generated),
# ufw extra (none), ssh port (default), allowlist, reboot and time (defaults), confirm plan: n
out=$(pty "\n\nwiz-host\n\nbob\n$(cat /root/testkey.pub)\n\n\n\n203.0.113.5\n\n\nn\n" "SF_UI=plain $SF install")
grep -q '2200' <<<"$out" && pass "ssh port defaults to saved answer" || fail "ssh port defaults to saved answer"
grep -q 'SF_HOSTNAME=wiz-host' <<<"$out" && pass "summary shows typed answer" || fail "summary shows typed answer"
grep -Eq '^Components: base admin-user ufw ssh crowdsec unattended-upgrades audit' <<<"$out" && pass "plan shown after wizard" || fail "plan shown after wizard"
grep -q 'SF_CROWDSEC_ALLOWLIST=203.0.113.5' <<<"$out" && pass "summary shows the allowlist" || fail "summary shows the allowlist"
grep -q 'SF_UPGRADES_REBOOT_TIME=04:00' <<<"$out" && pass "summary shows the default reboot time" || fail "summary shows the default reboot time"
# With reboot "no" the time is not asked: the next line answers the plan confirmation.
out=$(pty "\n\nwiz-host\n\nbob\n$(cat /root/testkey.pub)\n\n\n\n\nno\nn\n" "SF_UI=plain $SF install")
grep -q 'Nothing changed' <<<"$out" && pass "reboot no skips the time question" || fail "reboot no skips the time question"
# "none" clears a saved allowlist (an empty answer keeps it).
printf 'SF_SSH_PORT=2200\nSF_CROWDSEC_ALLOWLIST="198.51.100.9"\n' > /etc/server-forge/answers.env
out=$(pty "\n\nwiz-host\n\nbob\n$(cat /root/testkey.pub)\n\n\n\nnone\n\n\nn\n" "SF_UI=plain $SF install")
grep -q 'never ban: (nothing listed)' <<<"$out" && pass "none clears the allowlist" || fail "none clears the allowlist"
# zabbix-agent picked by hand: server, version (with the warning), hostname, PSK; then n to the plan.
out=$(pty "\nzabbix-agent\n192.0.2.10\n8.0\n\n\nn\n" "SF_UI=plain $SF install")
grep -q 'not newer than the Zabbix server' <<<"$out" && pass "version question warns about the server" || fail "version question warns about the server"
grep -q 'SF_ZABBIX_SERVER=192.0.2.10' <<<"$out" && pass "summary shows the Zabbix server" || fail "summary shows the Zabbix server"
grep -q 'SF_ZABBIX_VERSION=8.0' <<<"$out" && pass "summary shows the chosen version" || fail "summary shows the chosen version"
grep -q 'not encrypted' <<<"$out" && pass "plan says PSK off is not encrypted" || fail "plan says PSK off is not encrypted"
# backups picked by hand: host, user, port, repo, extra paths (defaults); then n to the plan.
out=$(pty "\nbackups\n192.0.2.20\nu123\n\n\n\nn\n" "SF_UI=plain $SF install")
grep -q 'SF_BACKUP_HOST=192.0.2.20' <<<"$out" && pass "summary shows the backup host" || fail "summary shows the backup host"
grep -q 'SF_BACKUP_PORT=23' <<<"$out" && pass "backup port defaults to 23" || fail "backup port defaults to 23"
grep -q "SF_BACKUP_REPO=server-forge/$(hostname)" <<<"$out" && pass "repository defaults to server-forge/<hostname>" || fail "repository defaults to server-forge/<hostname>"
grep -q 'sftp://u123@192.0.2.20:23/' <<<"$out" && pass "plan shows the repository URL" || fail "plan shows the repository URL"
check_not "declined plan writes no state" test -e /var/lib/server-forge/state

done_tests
