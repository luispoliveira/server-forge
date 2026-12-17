# shellcheck shell=bash
DESCRIPTION="Zabbix agent 2 (7.0 or 8.0), optional PSK, UFW 10050 from the server only"
PROFILES=""
KEYS="SF_ZABBIX_SERVER SF_ZABBIX_VERSION SF_ZABBIX_HOSTNAME SF_ZABBIX_PSK"

# Zabbix's repository key (repo.zabbix.com/zabbix-official-repo-apr2024.gpg, fingerprint
# 4C3D 6F2C C75F 5146 754F C374 D913 219A B533 3005). Overridable only for the mismatch test; no answer key can set it.
: "${ZABBIX_KEY_SHA256:=caf7a03592bb0ce970bc5e3632fefd42f4ad62684f4de5cdeaf7c83046e28c56}"
ZABBIX_KEY_URL=https://repo.zabbix.com/zabbix-official-repo-apr2024.gpg
ZABBIX_KEYRING=/etc/apt/keyrings/zabbix.gpg
ZABBIX_SOURCE=/etc/apt/sources.list.d/zabbix.sources
ZABBIX_PREFS=/etc/apt/preferences.d/zabbix
ZABBIX_CONF=/etc/zabbix/zabbix_agent2.conf
ZABBIX_PSK_FILE=/etc/zabbix/server-forge.psk
ZABBIX_KEYS_SET="Server ServerActive Hostname TLSConnect TLSAccept TLSPSKIdentity TLSPSKFile"

defaults_zabbix_agent() {
  : "${SF_ZABBIX_VERSION:=7.0}" "${SF_ZABBIX_PSK:=no}" "${SF_ZABBIX_HOSTNAME:=${SF_HOSTNAME:-$(hostname)}}"
}

ask_zabbix_agent() {
  SF_ZABBIX_SERVER=$(ui_input "Zabbix server IP address (one IPv4 or IPv6, allowed on port 10050)" "${SF_ZABBIX_SERVER:-}")
  SF_ZABBIX_VERSION=$(ui_choose "Zabbix agent version (not newer than the Zabbix server, or it will not work)" "$SF_ZABBIX_VERSION" 7.0 8.0)
  SF_ZABBIX_HOSTNAME=$(ui_input "Host name in Zabbix" "$SF_ZABBIX_HOSTNAME")
  SF_ZABBIX_PSK=$(ui_input "Encrypt with a pre-shared key (yes/no)" "$SF_ZABBIX_PSK")
}

# Installed agent version as major.minor, empty when not installed.
zabbix_installed_version() {
  [ "$(dpkg-query -W -f '${db:Status-Status}' zabbix-agent2 2>/dev/null)" = installed ] || return 0
  dpkg-query -W -f '${Version}' zabbix-agent2 | sed -E 's/^[0-9]+://' | cut -d. -f1,2
}

validate_zabbix_agent() {
  local have
  [ -n "${SF_ZABBIX_SERVER:-}" ] || die "zabbix-agent needs SF_ZABBIX_SERVER (the Zabbix server's IP address)"
  [[ $SF_ZABBIX_SERVER != */* ]] && valid_ip_or_cidr "$SF_ZABBIX_SERVER" ||
    die "invalid SF_ZABBIX_SERVER: $SF_ZABBIX_SERVER (one IPv4 or IPv6 address, no range or name)"
  [[ $SF_ZABBIX_VERSION =~ ^(7\.0|8\.0)$ ]] || die "invalid SF_ZABBIX_VERSION: $SF_ZABBIX_VERSION (7.0 or 8.0)"
  [[ $SF_ZABBIX_HOSTNAME =~ ^[A-Za-z0-9._-]{1,128}$ ]] || die "invalid SF_ZABBIX_HOSTNAME: $SF_ZABBIX_HOSTNAME (letters, digits, . _ -)"
  [[ $SF_ZABBIX_PSK =~ ^(yes|no)$ ]] || die "invalid SF_ZABBIX_PSK: $SF_ZABBIX_PSK (yes or no)"
  have=$(zabbix_installed_version)
  if [ -n "$have" ] && [ "$(printf '%s\n' "$have" "$SF_ZABBIX_VERSION" | sort -V | tail -1)" != "$SF_ZABBIX_VERSION" ]; then
    die "Zabbix agent $have is installed and $SF_ZABBIX_VERSION was asked: no downgrade, run server-forge uninstall zabbix-agent first"
  fi
}

# 7.0 keeps arm64 in a tree of its own; 8.0 has every architecture in one.
zabbix_repo_url() {
  case $SF_ZABBIX_VERSION:$(dpkg --print-architecture) in
    7.0:arm64) echo https://repo.zabbix.com/zabbix/7.0/ubuntu-arm64 ;;
    7.0:*) echo https://repo.zabbix.com/zabbix/7.0/ubuntu ;;
    *) echo "https://repo.zabbix.com/zabbix/$SF_ZABBIX_VERSION/stable/ubuntu" ;;
  esac
}

plan_zabbix_agent() {
  echo "add Zabbix's apt repository ($(zabbix_repo_url), key checked by sha256); install zabbix-agent2 $SF_ZABBIX_VERSION"
  echo "Server/ServerActive=$SF_ZABBIX_SERVER Hostname=$SF_ZABBIX_HOSTNAME"
  if [ "$SF_ZABBIX_PSK" = yes ]; then echo "PSK encryption both ways (identity PSK-$SF_ZABBIX_HOSTNAME)"
  else echo "no PSK: agent traffic is not encrypted"; fi
  if command -v ufw >/dev/null || [[ ${SELECTED:-} == *" ufw "* ]]; then
    echo "UFW: allow 10050/tcp from $SF_ZABBIX_SERVER only"
  fi
}

# Adds the repository; dies before writing anything when the key is not the pinned one.
zabbix_repo() {
  local key
  if ! { [ -f "$ZABBIX_KEYRING" ] && sha256sum "$ZABBIX_KEYRING" | grep -q "^$ZABBIX_KEY_SHA256 "; }; then
    key=$(mktemp)
    curl -fsSL --retry 3 -o "$key" "$ZABBIX_KEY_URL" || die "cannot download the Zabbix repository key"
    sha256sum "$key" | grep -q "^$ZABBIX_KEY_SHA256 " ||
      die "Zabbix repository key mismatch ($ZABBIX_KEY_URL): expected sha256 $ZABBIX_KEY_SHA256"
    install -d -m 755 "${ZABBIX_KEYRING%/*}"
    install -m 644 "$key" "$ZABBIX_KEYRING"
    rm -f "$key"
  fi
  put_file "$ZABBIX_SOURCE" <<CONF
Types: deb
URIs: $(zabbix_repo_url)
Suites: $(sed -n 's/^VERSION_CODENAME=//p' /etc/os-release)
Components: main
Signed-By: $ZABBIX_KEYRING
CONF
  # Ubuntu's universe also has zabbix-agent2: the agent comes from Zabbix's repository only.
  put_file "$ZABBIX_PREFS" <<'CONF'
Package: zabbix-agent2
Pin: origin repo.zabbix.com
Pin-Priority: 990

Package: zabbix-agent2
Pin: release o=Ubuntu
Pin-Priority: -1
CONF
}

# zabbix_conf: the config without the keys server-forge sets, then those keys, so a second run writes the same file.
zabbix_conf() {
  local re
  re="^($(tr ' ' '|' <<<"$ZABBIX_KEYS_SET"))="
  grep -Ev "$re|^# server-forge\$" "$ZABBIX_CONF" || true
  echo "# server-forge"
  printf 'Server=%s\nServerActive=%s\nHostname=%s\n' "$SF_ZABBIX_SERVER" "$SF_ZABBIX_SERVER" "$SF_ZABBIX_HOSTNAME"
  [ "$SF_ZABBIX_PSK" = yes ] &&
    printf 'TLSConnect=psk\nTLSAccept=psk\nTLSPSKIdentity=PSK-%s\nTLSPSKFile=%s\n' "$SF_ZABBIX_HOSTNAME" "$ZABBIX_PSK_FILE"
  return 0
}

zabbix_rule() { echo "from $SF_ZABBIX_SERVER to any port 10050 proto tcp"; }

# The PSK: generated once into the secrets file, shown on the terminal only (fd 3), never in the log.
zabbix_psk() {
  local psk tmp
  psk=$(secret_get ZABBIX_PSK || true)
  if [ -z "$psk" ]; then
    psk=$(head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')
    secret_set ZABBIX_PSK "$psk"
    ui_warn "Zabbix PSK (shown once, also in $SECRETS): identity PSK-$SF_ZABBIX_HOSTNAME key $psk"
  fi
  tmp=$(mktemp)
  printf '%s\n' "$psk" >"$tmp"
  if ! cmp -s "$tmp" "$ZABBIX_PSK_FILE"; then install -m 640 -o root -g zabbix "$tmp" "$ZABBIX_PSK_FILE"; fi
  rm -f "$tmp"
}

apply_zabbix_agent() {
  local before r
  zabbix_repo
  if [ "$(zabbix_installed_version)" != "$SF_ZABBIX_VERSION" ]; then
    apt-get update -q
    apt_get install zabbix-agent2
  fi
  before=$(cat "$ZABBIX_CONF" "$ZABBIX_PSK_FILE" 2>/dev/null || true)
  if [ "$SF_ZABBIX_PSK" = yes ]; then zabbix_psk; else rm -f "$ZABBIX_PSK_FILE"; fi
  zabbix_conf | put_file "$ZABBIX_CONF"
  systemctl enable zabbix-agent2
  if [ "$before" != "$(cat "$ZABBIX_CONF" "$ZABBIX_PSK_FILE" 2>/dev/null || true)" ]; then
    systemctl restart zabbix-agent2
  else
    systemctl start zabbix-agent2
  fi
  command -v ufw >/dev/null || return 0
  # Only the rule for the current address: earlier ones server-forge added go.
  for r in $(sed -n 's/^ufw-rule \(from .* port 10050 proto tcp\)$/\1/p' "$STATE" 2>/dev/null | tr ' ' '#'); do
    r=${r//#/ }
    [ "$r" = "$(zabbix_rule)" ] && continue
    # shellcheck disable=SC2086
    ufw delete allow $r
    state_del "ufw-rule $r"
  done
  if ! ufw show added | grep -qxF "ufw allow $(zabbix_rule)"; then
    # shellcheck disable=SC2046
    ufw allow $(zabbix_rule)
    state_add "ufw-rule $(zabbix_rule)"
  fi
}

doctor_zabbix_agent() {
  doctor_check "zabbix agent active" systemctl is-active zabbix-agent2
  doctor_check "agent points at $SF_ZABBIX_SERVER" grep -qx "Server=$SF_ZABBIX_SERVER" "$ZABBIX_CONF"
  if command -v ufw >/dev/null; then
    doctor_check "firewall allows 10050/tcp from $SF_ZABBIX_SERVER" bash -c "ufw show added | grep -qxF 'ufw allow $(zabbix_rule)'"
  fi
}

uninstall_zabbix_agent() {
  local r
  apt_get purge zabbix-agent2
  rm -f "$ZABBIX_SOURCE" "$ZABBIX_PREFS" "$ZABBIX_KEYRING" "$ZABBIX_PSK_FILE"
  secret_del ZABBIX_PSK # a reinstall generates and shows a new key
  for r in $(sed -n 's/^ufw-rule \(from .* port 10050 proto tcp\)$/\1/p' "$STATE" 2>/dev/null | tr ' ' '#'); do
    r=${r//#/ }
    # shellcheck disable=SC2086
    ufw delete allow $r || true
    state_del "ufw-rule $r"
  done
  apt-get update -q || true
}
