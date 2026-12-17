#!/usr/bin/env bash
# redis: distro Redis on loopback, generated requirepass, maxmemory 1/10 of RAM with allkeys-lru.
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
make_answers

MAIN=/etc/redis/redis.conf
CONF=/etc/redis/server-forge.conf
SECRETS=/etc/server-forge/secrets
MEM_MB=$(($(awk '/^MemTotal:/ { print $2 }' /proc/meminfo) / 1024))
WANT=$((MEM_MB / 10)); [ "$WANT" -ge 64 ] || WANT=64
pw() { sed -n 's/^REDIS_PASSWORD=//p' "$SECRETS"; }
cli() { REDISCLI_AUTH=$(pw) redis-cli --no-auth-warning "$@"; }
loopback_only() {
  local a
  a=$(ss -ltnH "sport = :$1" | awk '{ print $4 }')
  [ -n "$a" ] && ! grep -Evq '^(127\.0\.0\.1|\[::1\]):' <<<"$a"
}

echo "redis: install"
out1=$(inst "redis" 2>&1)
check "install exits 0" test -n "$(pw)"
check "service active" systemctl is-active redis-server
check "6379 on loopback only" loopback_only 6379
check_out "no password, no PING" 'NOAUTH' redis-cli ping
check_out "PING with the secret" '^PONG$' cli ping
check "maxmemory is RAM/10" test "$(cli config get maxmemory | sed -n 2p)" = $((WANT * 1024 * 1024))
check "policy allkeys-lru" test "$(cli config get maxmemory-policy | sed -n 2p)" = allkeys-lru
check "protected mode" test "$(cli config get protected-mode | sed -n 2p)" = yes
[ -n "$(pw)" ] && grep -qF "$(pw)" <<<"$out1" && pass "first run prints the password" || fail "first run prints the password"

echo "redis: idempotence"
p1=$(pw); md5sum "$MAIN" "$CONF" > /var/tmp/redis-sums
out2=$(inst "redis" 2>&1)
check "second run exits 0" systemctl is-active redis-server
check "files unchanged" md5sum -c --quiet /var/tmp/redis-sums
check "one include line" test "$(grep -c "^include $CONF\$" "$MAIN")" = 1
check "password unchanged" test "$(pw)" = "$p1"
grep -qF "$p1" <<<"$out2" && fail "second run does not print the password" || pass "second run does not print the password"
check_not "password not in the log" grep -qF "$p1" /var/log/server-forge.log
check_not "password not in the answers" grep -qF "$p1" /etc/server-forge/answers.env
check "config not world-readable" test "$(stat -c %a "$CONF")" = 640

echo "redis: doctor"
check "doctor passes" "$SF" doctor
systemctl stop redis-server
check_out "doctor flags Redis down" 'FAIL.*Redis' "$SF" doctor
systemctl start redis-server
cli config set bind '* -::*' >/dev/null
check_out "doctor flags Redis on every address" 'FAIL.*loopback only' "$SF" doctor
cli config set bind '127.0.0.1 -::1' >/dev/null
cli config set maxmemory 0 >/dev/null
check_out "doctor flags no maxmemory" 'FAIL.*maxmemory' "$SF" doctor
cli config set maxmemory "$((WANT * 1024 * 1024))" >/dev/null
check "doctor passes again" "$SF" doctor

echo "redis: uninstall"
check "uninstall exits 0" "$SF" uninstall redis
check_not "service gone" systemctl is-active redis-server
check_not "package removed" installed redis-server
check_not "include line removed" grep -q "^include $CONF" "$MAIN"
check_not "config removed" test -e "$CONF"
check_not "secret removed" grep -q '^REDIS_PASSWORD=' "$SECRETS"
check_not "component left the state" grep -qx 'component redis' /var/lib/server-forge/state
done_tests
