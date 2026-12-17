# shellcheck shell=bash
DESCRIPTION="PostgreSQL (distro) on localhost, memory from RAM, optional app database"
PROFILES="db"
KEYS="SF_POSTGRES_DB"

pg_major() { case $(os_version) in 24.04) echo 16 ;; *) echo 18 ;; esac; }
pg_conf() { echo "/etc/postgresql/$(pg_major)/main/conf.d/server-forge.conf"; }
pg_secret_key() { echo "POSTGRES_${SF_POSTGRES_DB^^}_PASSWORD"; }
# pg_sql: psql as postgres, SQL on stdin or -c; from / so postgres can read its working directory.
pg_sql() { (cd / && runuser -u postgres -- psql -X -q -tA -v ON_ERROR_STOP=1 "$@"); }
pg_up() { command -v pg_isready >/dev/null && pg_isready -q -h 127.0.0.1; }
pg_role_exists() { [ "$(pg_sql -c "select 1 from pg_roles where rolname = '$1'")" = 1 ]; }

defaults_postgresql() { : "${SF_POSTGRES_DB:=}"; }

ask_postgresql() {
  SF_POSTGRES_DB=$(ui_input "Application database and role name (empty for none)" "$SF_POSTGRES_DB")
}

validate_postgresql() {
  [ -n "$SF_POSTGRES_DB" ] || return 0
  [[ $SF_POSTGRES_DB =~ ^[a-z_][a-z0-9_]{0,62}$ ]] && [[ ! $SF_POSTGRES_DB =~ ^(postgres|template0|template1)$ ]] ||
    die "invalid SF_POSTGRES_DB: $SF_POSTGRES_DB (lower-case letters, digits, _; not postgres or template0/1)"
  # A role someone made by hand keeps its password: never reset it.
  if [ -z "$(secret_get "$(pg_secret_key)" || true)" ] && pg_up && pg_role_exists "$SF_POSTGRES_DB"; then
    die "role $SF_POSTGRES_DB exists but server-forge has no password for it ($(pg_secret_key)): pick another SF_POSTGRES_DB"
  fi
}

# pg_tuning: the conf.d file, from RAM. Same RAM, same file.
pg_tuning() {
  local mb mwm wm
  mb=$(mem_mb)
  mwm=$((mb / 16)); [ "$mwm" -le 2048 ] || mwm=2048
  wm=$((mb / 256)); [ "$wm" -ge 4 ] || wm=4
  cat <<CONF
# server-forge: memory from RAM (${mb}MB). Override in a later file of this directory (zz-*.conf).
listen_addresses = 'localhost'
shared_buffers = $((mb / 4))MB
effective_cache_size = $((mb * 3 / 4))MB
maintenance_work_mem = ${mwm}MB
work_mem = ${wm}MB
CONF
}

plan_postgresql() {
  echo "install PostgreSQL $(pg_major) from Ubuntu, listening on localhost only"
  echo "memory from RAM: $(pg_tuning | sed -n 's/ = /=/p' | grep -v listen | tr '\n' ' ')"
  if [ -n "$SF_POSTGRES_DB" ]; then echo "database and role $SF_POSTGRES_DB (password generated, shown once)"
  else echo "no application database (SF_POSTGRES_DB empty)"; fi
}

apply_postgresql() {
  local conf before i
  pkg_installed postgresql "postgresql-$(pg_major)" || apt_get install postgresql
  conf=$(pg_conf)
  before=$(cat "$conf" 2>/dev/null || true)
  pg_tuning | put_file "$conf"
  systemctl enable postgresql
  # shared_buffers needs a restart; only when the file changed, so a second run does not drop connections.
  if [ "$before" != "$(cat "$conf")" ]; then systemctl restart postgresql; else systemctl start postgresql; fi
  for i in $(seq 30); do pg_up && break; sleep 1; done
  pg_up
  [ -z "$SF_POSTGRES_DB" ] || pg_app_db
}

# Role and database SF_POSTGRES_DB; the password is generated once and shown on the terminal only (fd 3).
pg_app_db() {
  local db=$SF_POSTGRES_DB key pw new=
  key=$(pg_secret_key)
  pw=$(secret_get "$key" || true)
  # validate_postgresql only sees the roles when PostgreSQL was running: check again now that it is.
  if [ -z "$pw" ] && pg_role_exists "$db"; then
    die "role $db exists but server-forge has no password for it ($key): pick another SF_POSTGRES_DB"
  fi
  [ -n "$pw" ] || { pw=$(gen_password); secret_set "$key" "$pw"; new=1; }
  # On stdin, so the password is in no command line (ps) nor in the ERR trap's $BASH_COMMAND.
  pg_role_exists "$db" || printf 'CREATE ROLE "%s" LOGIN PASSWORD '\''%s'\'';\n' "$db" "$pw" | pg_sql
  [ "$(pg_sql -c "select 1 from pg_database where datname = '$db'")" = 1 ] ||
    pg_sql -c "CREATE DATABASE \"$db\" OWNER \"$db\""
  [ -z "$new" ] || ui_warn "PostgreSQL (shown once, also in $SECRETS): postgresql://$db:$pw@127.0.0.1:5432/$db"
}

pg_login() { PGPASSWORD=$(secret_get "$(pg_secret_key)") psql -X -h 127.0.0.1 -U "$SF_POSTGRES_DB" -d "$SF_POSTGRES_DB" -tAc 'select 1'; }

doctor_postgresql() {
  doctor_check "PostgreSQL accepts connections" pg_up
  doctor_check "PostgreSQL listens on loopback only" loopback_only 5432
  [ -z "${SF_POSTGRES_DB:-}" ] || doctor_check "role $SF_POSTGRES_DB logs in with its secret" pg_login
}

# Removed, not purged: /var/lib/postgresql, the roles and their secrets stay.
uninstall_postgresql() {
  rm -f "$(pg_conf)"
  systemctl disable --now postgresql "postgresql@$(pg_major)-main" || true # remove alone leaves the server running
  apt_get remove postgresql-common
}
