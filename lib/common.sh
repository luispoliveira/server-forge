# shellcheck shell=bash
# Shared helpers: messages, system check, answers file, state, secrets, validators.

SF_ETC=/etc/server-forge
ANSWERS=$SF_ETC/answers.env
SECRETS=$SF_ETC/secrets
STATE=/var/lib/server-forge/state
LOG=/var/log/server-forge.log

die() { printf 'server-forge: %s\n' "$*" >&2; exit 1; }

os_version() { sed -n 's/^VERSION_ID=//p' "${SF_OS_RELEASE:-/etc/os-release}" | tr -d '"'; }

require_system() {
  local f=${SF_OS_RELEASE:-/etc/os-release} id ver
  id=$(sed -n 's/^ID=//p' "$f" | tr -d '"')
  ver=$(os_version)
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
      # "if", not "&&": an unset last key would make the whole group fail under set -e.
      for k in "$@"; do if [ -n "${!k:-}" ]; then printf '%s="%s"\n' "$k" "${!k}"; fi; done
    } >"$ANSWERS.tmp"
  )
  mv "$ANSWERS.tmp" "$ANSWERS"
}

# State lines: "component <name>", "ufw-rule <rule>" (only these rules are ever deleted), "ssh-private" (public SSH
# closed by tailscale; SSH is allowed only on tailscale0).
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
secret_del() {
  [ -f "$SECRETS" ] || return 0
  ( umask 077; { grep -v "^$1=" "$SECRETS" || true; } >"$SECRETS.tmp" )
  mv "$SECRETS.tmp" "$SECRETS"
}
gen_password() {
  local raw
  raw=$(head -c 512 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9')
  printf '%s' "${raw:0:24}"
}

# apt_get ARGS...: non-interactive apt-get; when it fails (e.g. 404 because a mirror republished since the last
# update, or no lists yet), refresh the lists and retry; if that fails too (a mirror half-way through a sync), wait
# 30s and try once more.
apt_get() {
  local o=(-y -q -o Acquire::Retries=3 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
  apt_try() { apt-get update -q -o Acquire::Retries=3 && DEBIAN_FRONTEND=noninteractive apt-get "${o[@]}" "$@"; }
  if ! DEBIAN_FRONTEND=noninteractive apt-get "${o[@]}" "$@"; then
    apt_try "$@" || { sleep 30; apt_try "$@"; } || return
  fi
  wait_systemd
}

# A libc6 upgrade makes systemd re-execute itself: for a few seconds systemctl cannot connect ("Connection refused").
wait_systemd() {
  local i
  for i in $(seq 30); do systemctl show -p Version --value >/dev/null 2>&1 && return; sleep 1; done
}

# put_file PATH: stdin to PATH (0644), only when the content differs, so a second run changes nothing.
put_file() {
  local tmp
  tmp=$(mktemp)
  cat >"$tmp"
  if cmp -s "$tmp" "$1"; then rm -f "$tmp"; else install -m 644 "$tmp" "$1"; rm -f "$tmp"; fi
}

# pkg_installed PKG...: every PKG is installed.
pkg_installed() {
  local p
  for p; do [ "$(dpkg-query -W -f '${db:Status-Status}' "$p" 2>/dev/null)" = installed ] || return 1; done
}

mem_mb() { echo $(($(awk '/^MemTotal:/ { print $2 }' /proc/meminfo) / 1024)); }

# loopback_only PORT: something listens on TCP PORT, and only on 127.0.0.1 / ::1.
loopback_only() {
  local a
  a=$(ss -ltnH "sport = :$1" | awk '{ print $4 }')
  [ -n "$a" ] && ! grep -Evq '^(127\.0\.0\.1|\[::1\]):' <<<"$a"
}

valid_port() { [[ $1 =~ ^[0-9]{1,5}$ ]] && [ "$1" -ge 1 ] && [ "$1" -le 65535 ]; }

# valid_ip_or_cidr ADDR[/PREFIX]: strict, because cscli drops an entry it dislikes and still exits 0.
valid_ip_or_cidr() {
  local a=$1 p= g n=0 oct='(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])'
  if [[ $a == */* ]]; then
    p=${a#*/} a=${a%%/*}
    [[ $p =~ ^(0|[1-9][0-9]{0,2})$ ]] || return 1
  fi
  if [[ $a != *:* ]]; then
    [ -z "$p" ] || [ "$p" -le 32 ] || return 1
    [[ $a =~ ^$oct\.$oct\.$oct\.$oct$ ]]
    return
  fi
  [ -z "$p" ] || [ "$p" -le 128 ] || return 1
  [[ $a =~ ^[0-9A-Fa-f:]+$ && $a != *:::* && $a != *::*::* && $a != :[!:]* && $a != *[!:]: ]] || return 1
  local IFS=:
  for g in $a; do
    [ -z "$g" ] && continue
    [ "${#g}" -le 4 ] || return 1
    n=$((n + 1))
  done
  if [[ $a == *::* ]]; then [ "$n" -le 7 ]; else [ "$n" -eq 8 ]; fi
}

# The port sshd uses now (first one), from its effective config.
# ssh_ufw_rule PORT: the UFW rule (as given to "ufw allow") that lets SSH in on PORT: from anywhere, or only through
# the tailnet while public SSH is closed. ufw, ssh and tailscale all use it, so the strings never drift.
ssh_ufw_rule() { if state_has ssh-private; then ssh_tailnet_rule "$1"; else echo "$1/tcp"; fi; }
ssh_tailnet_rule() { echo "in on tailscale0 to any port $1 proto tcp"; }

# ufw_allows RULE: UFW has RULE among its user rules (whoever added it).
ufw_allows() { ufw show added 2>/dev/null | grep -qxF "ufw allow $1"; }

current_ssh_port() {
  local p
  # sshd -T needs its runtime dir, which a socket-activated sshd only creates on the first connection.
  [ -d /run/sshd ] || install -d -m 755 /run/sshd 2>/dev/null || true
  p=$(sshd -T 2>/dev/null | awk '$1 == "port" { print $2; exit }')
  printf '%s' "${p:-22}"
}

# need_admin COMPONENT: dies unless SF_ADMIN_USER exists or admin-user is selected (SELECTED, set by install).
need_admin() {
  [ -n "${SF_ADMIN_USER:-}" ] || die "$1 needs SF_ADMIN_USER"
  id "$SF_ADMIN_USER" >/dev/null 2>&1 || [[ ${SELECTED:-} == *" admin-user "* ]] ||
    die "$1: admin user $SF_ADMIN_USER does not exist: select admin-user too"
}

# admin_home USER
admin_home() { { getent passwd "$1" || true; } | cut -d: -f6; }

# doctor_warn/doctor_info TEXT: a line to read, never a failure.
doctor_warn() { ui_line WARN "$1"; }
doctor_info() { ui_line INFO "$1"; }
in_container() { systemd-detect-virt --container -q 2>/dev/null; }

# doctor_check DESCRIPTION CMD...: one PASS/FAIL line; failures counted in DOCTOR_FAILS.
DOCTOR_FAILS=0
doctor_check() {
  local d=$1; shift
  if "$@" >/dev/null 2>&1; then ui_line PASS "$d"; else ui_line FAIL "$d"; DOCTOR_FAILS=$((DOCTOR_FAILS + 1)); fi
}
