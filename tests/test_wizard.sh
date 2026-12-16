#!/usr/bin/env bash
# Wizard: gum fallback, plain wizard through a pty, saved defaults, secrets.
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
make_answers
# Runs CMD in a pty fed by INPUT. script never sends EOF to the pty, so a missing answer would hang: timeout guards it.
pty() { printf '%b' "$1" | timeout 120 script -qec "$2" /dev/null 2>&1; }
# Full plain-wizard answers: profile, components, hostname, timezone, user, pubkey, password, extra ports, ssh port, then NO to the plan.
ALL_DEFAULTS='\n\n\n\n\n\n\n\n\nn\n'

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
# Answers: profile (default), components (default), hostname, timezone (default), admin user, pubkey, password (empty → generated), ssh port (default), ufw extra (none), confirm plan: n
out=$(pty "\n\nwiz-host\n\nbob\n$(cat /root/testkey.pub)\n\n\n\nn\n" "SF_UI=plain $SF install")
grep -q '2200' <<<"$out" && pass "ssh port defaults to saved answer" || fail "ssh port defaults to saved answer"
grep -q 'SF_HOSTNAME=wiz-host' <<<"$out" && pass "summary shows typed answer" || fail "summary shows typed answer"
grep -Eq '^Components: base admin-user ufw ssh' <<<"$out" && pass "plan shown after wizard" || fail "plan shown after wizard"
check_not "declined plan writes no state" test -e /var/lib/server-forge/state

done_tests
