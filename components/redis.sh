# shellcheck shell=bash
DESCRIPTION="Redis (distro) on localhost, generated password, maxmemory 1/10 of RAM"
PROFILES="db"
KEYS=""

REDIS_MAIN=/etc/redis/redis.conf
REDIS_CONF=/etc/redis/server-forge.conf
REDIS_INCLUDE="include $REDIS_CONF"

redis_maxmemory_mb() { local m=$(($(mem_mb) / 10)); [ "$m" -ge 64 ] || m=64; echo "$m"; }

validate_redis() { :; } # no answers

plan_redis() {
  echo "install Redis from Ubuntu, listening on localhost only, password generated (shown once)"
  echo "maxmemory $(redis_maxmemory_mb)mb, policy allkeys-lru"
}

# Redis keeps the last value of a directive: one include at the end of redis.conf overrides the distro's lines.
apply_redis() {
  local pw new= tmp before
  pkg_installed redis-server || apt_get install redis-server
  pw=$(secret_get REDIS_PASSWORD || true)
  [ -n "$pw" ] || { pw=$(gen_password); secret_set REDIS_PASSWORD "$pw"; new=1; }
  before=$(cat "$REDIS_MAIN" "$REDIS_CONF" 2>/dev/null || true)
  grep -qxF "$REDIS_INCLUDE" "$REDIS_MAIN" || printf '\n# server-forge\n%s\n' "$REDIS_INCLUDE" >>"$REDIS_MAIN"
  tmp=$(mktemp)
  printf '# server-forge\nbind 127.0.0.1 -::1\nprotected-mode yes\nrequirepass %s\nmaxmemory %smb\nmaxmemory-policy allkeys-lru\n' \
    "$pw" "$(redis_maxmemory_mb)" >"$tmp"
  cmp -s "$tmp" "$REDIS_CONF" || install -m 640 -o redis -g redis "$tmp" "$REDIS_CONF"
  rm -f "$tmp"
  systemctl enable redis-server
  if [ "$before" != "$(cat "$REDIS_MAIN" "$REDIS_CONF")" ]; then systemctl restart redis-server; else systemctl start redis-server; fi
  [ -z "$new" ] || ui_warn "Redis password (shown once, also in $SECRETS as REDIS_PASSWORD): $pw"
}

redis_ping() { [ "$(REDISCLI_AUTH=$(secret_get REDIS_PASSWORD) redis-cli --no-auth-warning ping)" = PONG ]; }
redis_maxmemory_set() {
  [ "$(REDISCLI_AUTH=$(secret_get REDIS_PASSWORD) redis-cli --no-auth-warning config get maxmemory | sed -n 2p)" != 0 ]
}

doctor_redis() {
  doctor_check "Redis active" systemctl is-active redis-server
  doctor_check "Redis listens on loopback only" loopback_only 6379
  doctor_check "Redis answers with REDIS_PASSWORD" redis_ping
  doctor_check "Redis has a maxmemory" redis_maxmemory_set
}

uninstall_redis() {
  systemctl disable --now redis-server || true # remove alone leaves it running
  apt_get remove redis-server
  rm -f "$REDIS_CONF"
  if [ -f "$REDIS_MAIN" ]; then
    grep -vxF -e "$REDIS_INCLUDE" -e '# server-forge' "$REDIS_MAIN" >"$REDIS_MAIN.tmp" || true
    cat "$REDIS_MAIN.tmp" >"$REDIS_MAIN" # keeps owner and mode
    rm -f "$REDIS_MAIN.tmp"
  fi
  secret_del REDIS_PASSWORD
}
