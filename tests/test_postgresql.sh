#!/usr/bin/env bash
# postgresql: distro PostgreSQL on loopback, memory from RAM, optional app database with a generated password.
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
make_answers

VER=$(sed -n 's/^VERSION_ID=//p' /etc/os-release | tr -d '"')
case $VER in 24.04) MAJOR=16 ;; *) MAJOR=18 ;; esac
CONF=/etc/postgresql/$MAJOR/main/conf.d/server-forge.conf
SECRETS=/etc/server-forge/secrets
MEM_MB=$(($(awk '/^MemTotal:/ { print $2 }' /proc/meminfo) / 1024))
sql() { (cd / && runuser -u postgres -- psql -X -tAc "$1"); }
setting_mb() { sql "select setting::bigint * 8 / 1024 from pg_settings where name = '$1'"; }
setting_kb_mb() { sql "select setting::bigint / 1024 from pg_settings where name = '$1'"; }
restart_pg() { systemctl restart postgresql; for _ in $(seq 30); do pg_isready -q -h 127.0.0.1 && return; sleep 1; done; }
started() { sql 'select pg_postmaster_start_time()'; }
loopback_only() {
  local a
  a=$(ss -ltnH "sport = :$1" | awk '{ print $4 }')
  [ -n "$a" ] && ! grep -Evq '^(127\.0\.0\.1|\[::1\]):' <<<"$a"
}
login() { PGPASSWORD=$(sed -n "s/^$2=//p" "$SECRETS") psql -X -h 127.0.0.1 -U "$1" -d "$1" -tAc 'select current_user'; }

echo "postgresql: validation"
check_not "invalid name refused" inst "postgresql" "SF_POSTGRES_DB=App-1"
check_not "postgres refused" inst "postgresql" "SF_POSTGRES_DB=postgres"
check_not "template1 refused" inst "postgresql" "SF_POSTGRES_DB=template1"
check_out "invalid name explained" 'SF_POSTGRES_DB' inst "postgresql" "SF_POSTGRES_DB=App-1"
check_not "nothing installed" installed postgresql

echo "postgresql: install without a database"
check "install exits 0" inst "postgresql"
check "PostgreSQL $MAJOR" test -d "/usr/lib/postgresql/$MAJOR"
check "accepts connections" pg_isready -q -h 127.0.0.1
check "5432 on loopback only" loopback_only 5432
check "shared_buffers is RAM/4" test "$(setting_mb shared_buffers)" = $((MEM_MB / 4))
check "effective_cache_size is RAM*3/4" test "$(setting_mb effective_cache_size)" = $((MEM_MB * 3 / 4))
MWM=$((MEM_MB / 16)); [ "$MWM" -le 2048 ] || MWM=2048
WM=$((MEM_MB / 256)); [ "$WM" -ge 4 ] || WM=4
check "maintenance_work_mem is RAM/16 (max 2GB)" test "$(setting_kb_mb maintenance_work_mem)" = "$MWM"
check "work_mem is RAM/256 (min 4MB)" test "$(setting_kb_mb work_mem)" = "$WM"
check_not "no database secret" grep -q '^POSTGRES_' "$SECRETS"
check "only the postgres role logs in" test "$(sql 'select count(*) from pg_roles where rolcanlogin')" = 1

echo "postgresql: idempotence"
md5sum "$CONF" > /var/tmp/pg-sums; t1=$(started)
check "second run exits 0" inst "postgresql"
check "tuning file unchanged" md5sum -c --quiet /var/tmp/pg-sums
check "not restarted" test "$(started)" = "$t1"

echo "postgresql: application database"
out1=$(inst "postgresql" "SF_POSTGRES_DB=app" 2>&1)
pw=$(sed -n 's/^POSTGRES_APP_PASSWORD=//p' "$SECRETS")
check "password generated" test -n "$pw"
grep -qF "postgresql://app:$pw@127.0.0.1:5432/app" <<<"$out1" && pass "first run prints the URL" || fail "first run prints the URL"
check "app logs in with the secret" test "$(login app POSTGRES_APP_PASSWORD)" = app
check "app owns database app" test "$(sql "select pg_get_userbyid(datdba) from pg_database where datname = 'app'")" = app
out2=$(inst "postgresql" "SF_POSTGRES_DB=app" 2>&1)
grep -qF "$pw" <<<"$out2" && fail "second run does not print the password" || pass "second run does not print the password"
check "password unchanged" test "$(sed -n 's/^POSTGRES_APP_PASSWORD=//p' "$SECRETS")" = "$pw"
check_not "password not in the log" grep -qF "$pw" /var/log/server-forge.log
check_not "password not in the answers" grep -qF "$pw" /etc/server-forge/answers.env
check "answer saved" grep -qx 'SF_POSTGRES_DB="app"' /etc/server-forge/answers.env

echo "postgresql: existing data"
sql 'create role shop2 login' >/dev/null
check_out "role without secret refused" 'shop2' inst "postgresql" "SF_POSTGRES_DB=shop2"
check "role password untouched" test "$(sql "select rolpassword is null from pg_authid where rolname = 'shop2'")" = t
check "renamed database exits 0" inst "postgresql" "SF_POSTGRES_DB=shop"
check "old database kept" test "$(sql "select count(*) from pg_database where datname in ('app', 'shop')")" = 2
check "old secret kept" grep -q '^POSTGRES_APP_PASSWORD=' "$SECRETS"
check "shop logs in" test "$(login shop POSTGRES_SHOP_PASSWORD)" = shop
sql 'create role shop3 login' >/dev/null
systemctl stop postgresql
check_not "role without secret refused while PostgreSQL is down" inst "postgresql" "SF_POSTGRES_DB=shop3"
check_not "no secret left for shop3" grep -q '^POSTGRES_SHOP3_PASSWORD=' "$SECRETS"
restart_pg
check "shop3's password untouched" test "$(sql "select rolpassword is null from pg_authid where rolname = 'shop3'")" = t
inst "postgresql" "SF_POSTGRES_DB=shop" >/dev/null 2>&1 # a refused run still saved shop3 as the answer

echo "postgresql: doctor"
check "doctor passes" "$SF" doctor
systemctl stop postgresql
check_out "doctor flags PostgreSQL down" 'FAIL.*(PostgreSQL|postgresql)' "$SF" doctor
systemctl start postgresql
echo "listen_addresses = '*'" > "${CONF%/*}/zz-test.conf"; restart_pg
check_out "doctor flags PostgreSQL on every address" 'FAIL.*loopback only' "$SF" doctor
rm "${CONF%/*}/zz-test.conf"; restart_pg
sql "alter role shop password 'wrong'" >/dev/null
check_out "doctor flags the role's password" 'FAIL.*logs in' "$SF" doctor
sql "alter role shop password '$(sed -n 's/^POSTGRES_SHOP_PASSWORD=//p' "$SECRETS")'" >/dev/null
check "doctor passes again" "$SF" doctor

echo "postgresql: wizard"
pty() { printf '%b' "$1" | timeout 120 script -qec "$2" /dev/null 2>&1; }
out=$(pty "\npostgresql\nwizdb\nn\n" "SF_UI=plain $SF install")
grep -q 'SF_POSTGRES_DB=wizdb' <<<"$out" && pass "wizard asks for the database" || fail "wizard asks for the database"

echo "postgresql: uninstall"
check "uninstall exits 0" "$SF" uninstall postgresql
check_not "server gone" pg_isready -q -h 127.0.0.1
check_not "server package removed" installed "postgresql-$MAJOR"
check "data kept" test -d "/var/lib/postgresql/$MAJOR/main"
check "secrets kept" grep -q '^POSTGRES_SHOP_PASSWORD=' "$SECRETS"
check_not "component left the state" grep -qx 'component postgresql' /var/lib/server-forge/state
done_tests
