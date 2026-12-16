# shellcheck shell=bash
# Sourced by every tests/test_*.sh, inside the test container (as root).
set -u
SF=/src/bin/server-forge
FAILS=0
pass() { printf '  ok   %s\n' "$*"; }
fail() { printf '  FAIL %s\n' "$*"; FAILS=$((FAILS + 1)); }
check() { local name=$1 out; shift; if out=$("$@" 2>&1); then pass "$name"; else fail "$name"; printf '%s\n' "$out" | sed 's/^/       | /' | tail -8; fi; }
check_not() { local name=$1; shift; if "$@" >/dev/null 2>&1; then fail "$name"; else pass "$name"; fi; }
# check_out NAME PATTERN CMD...: CMD's stdout+stderr matches the extended regex PATTERN
check_out() { local name=$1 pat=$2 out; shift 2; out=$("$@" 2>&1); if grep -Eq -- "$pat" <<<"$out"; then pass "$name"; else fail "$name"; printf '%s\n' "$out" | sed 's/^/       | /' | tail -15; fi; }
done_tests() { [ "$FAILS" -eq 0 ] && echo "  all passed" || { echo "  $FAILS failed"; exit 1; }; }

# A test key pair and an answers file for a headless minimal install.
make_answers() {
  [ -f /root/testkey ] || ssh-keygen -q -t ed25519 -N '' -C test -f /root/testkey
  cat > /root/answers.env <<ANS
# test answers
SF_PROFILE=minimal
SF_HOSTNAME=forge-test
SF_TIMEZONE="Europe/Lisbon"
SF_ADMIN_USER=alice
SF_ADMIN_PUBKEY="$(cat /root/testkey.pub)"
SF_SSH_PORT=2222
ANS
}

# inst COMPONENTS [KEY=value...]: headless install of only COMPONENTS, extra answers last so they win.
inst() {
  local c=$1; shift
  { cat /root/answers.env; echo "SF_COMPONENTS=\"$c\""; printf '%s\n' "$@"; } > /var/tmp/p.env
  "$SF" install --yes --config /var/tmp/p.env
}
installed() { [ "$(dpkg-query -W -f '${db:Status-Status}' "$1" 2>/dev/null)" = installed ]; }
