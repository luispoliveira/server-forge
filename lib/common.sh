# shellcheck shell=bash
# Shared helpers: messages, system check, answers file, state, secrets, validators.

SF_ETC=/etc/server-forge
ANSWERS=$SF_ETC/answers.env
SECRETS=$SF_ETC/secrets
STATE=/var/lib/server-forge/state
LOG=/var/log/server-forge.log

die() { printf 'server-forge: %s\n' "$*" >&2; exit 1; }

require_system() {
  local f=${SF_OS_RELEASE:-/etc/os-release} id ver
  id=$(sed -n 's/^ID=//p' "$f" | tr -d '"')
  ver=$(sed -n 's/^VERSION_ID=//p' "$f" | tr -d '"')
  case "$id:$ver" in
    ubuntu:24.04 | ubuntu:26.04) ;;
    *) die "needs Ubuntu 24.04 or 26.04 (this is ${id:-unknown} ${ver:-})" ;;
  esac
  [ "$(id -u)" = 0 ] || die "must run as root (sudo -i, then run it again)"
}

# load_answers FILE: KEY=value lines into SF_* variables. Parsed, never sourced: no expansion runs.
load_answers() {
  local f=$1 n=0 line k v
  [ -r "$f" ] || die "cannot read $f"
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    case "$line" in '' | '#'*) continue ;; esac
    [[ $line =~ ^(SF_[A-Z0-9_]+)=(.*)$ ]] || die "$f line $n: expected SF_KEY=value"
    k=${BASH_REMATCH[1]} v=${BASH_REMATCH[2]}
    [[ $k == *_PASSWORD ]] && die "$f line $n: passwords do not go in the answers file (they are generated or asked, and kept in $SECRETS)"
    if [[ $v =~ ^\"(.*)\"$ ]] || [[ $v =~ ^\'(.*)\'$ ]]; then v=${BASH_REMATCH[1]}; fi
    printf -v "$k" '%s' "$v"
  done <"$f"
}

# save_answers KEY...: the given keys that are set, double-quoted, mode 0600.
save_answers() {
  local k
  install -d -m 755 "$SF_ETC"
  (
    umask 077
    {
      echo "# server-forge answers ($(date -u +%Y-%m-%d)). Reuse with: server-forge install --config FILE"
      for k in "$@"; do [ -n "${!k:-}" ] && printf '%s="%s"\n' "$k" "${!k}"; done
    } >"$ANSWERS.tmp"
  )
  mv "$ANSWERS.tmp" "$ANSWERS"
}

state_has() { [ -f "$STATE" ] && grep -qxF -- "$*" "$STATE"; }
state_add() { mkdir -p "${STATE%/*}"; state_has "$*" || printf '%s\n' "$*" >>"$STATE"; }
state_del() { [ -f "$STATE" ] || return 0; grep -vxF -- "$*" "$STATE" >"$STATE.tmp" || true; mv "$STATE.tmp" "$STATE"; }
installed_components() { [ -f "$STATE" ] && sed -n 's/^component //p' "$STATE"; }

secret_get() { [ -f "$SECRETS" ] && sed -n "s/^$1=//p" "$SECRETS"; }
secret_set() {
  install -d -m 755 "$SF_ETC"
  (
    umask 077
    { [ -f "$SECRETS" ] && grep -v "^$1=" "$SECRETS"; printf '%s=%s\n' "$1" "$2"; } >"$SECRETS.tmp"
  )
  mv "$SECRETS.tmp" "$SECRETS"
  chmod 600 "$SECRETS"
}
gen_password() {
  local raw
  raw=$(head -c 512 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9')
  printf '%s' "${raw:0:24}"
}

# apt_get ARGS...: non-interactive apt-get; when it fails (e.g. 404 because a mirror republished since the last
# update), refresh the lists once and retry.
apt_get() {
  local o=(-y -q -o Acquire::Retries=3 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
  DEBIAN_FRONTEND=noninteractive apt-get "${o[@]}" "$@" && return
  apt-get update -q -o Acquire::Retries=3 && DEBIAN_FRONTEND=noninteractive apt-get "${o[@]}" "$@"
}

valid_port() { [[ $1 =~ ^[0-9]{1,5}$ ]] && [ "$1" -ge 1 ] && [ "$1" -le 65535 ]; }

# The port sshd uses now (first one), from its effective config.
current_ssh_port() {
  local p
  # sshd -T needs its runtime dir, which a socket-activated sshd only creates on the first connection.
  [ -d /run/sshd ] || install -d -m 755 /run/sshd 2>/dev/null || true
  p=$(sshd -T 2>/dev/null | awk '$1 == "port" { print $2; exit }')
  printf '%s' "${p:-22}"
}

# admin_home USER
admin_home() { { getent passwd "$1" || true; } | cut -d: -f6; }

# doctor_check DESCRIPTION CMD...: one PASS/FAIL line; failures counted in DOCTOR_FAILS.
DOCTOR_FAILS=0
doctor_check() {
  local d=$1; shift
  if "$@" >/dev/null 2>&1; then ui_line PASS "$d"; else ui_line FAIL "$d"; DOCTOR_FAILS=$((DOCTOR_FAILS + 1)); fi
}
