# shellcheck shell=bash
DESCRIPTION="CrowdSec with the nftables firewall bouncer"
PROFILES="minimal web docker-host db"
KEYS="SF_CROWDSEC_ALLOWLIST"

# CrowdSec's repository key at packagecloud (fingerprint 6A89 E3C2 303A 901A 8899 71D3 376E D532 6E93 CD0C).
# Overridable only for the mismatch test; no answer key can set it.
: "${CROWDSEC_KEY_SHA256:=cd5729fe6f95d29efc48f1cfe63e0d4a3088506cf99f3cf74b572c4b70429980}"
CROWDSEC_REPO=https://packagecloud.io/crowdsec/crowdsec
CROWDSEC_KEYRING=/etc/apt/keyrings/crowdsec.asc
CROWDSEC_SOURCE=/etc/apt/sources.list.d/crowdsec.sources
CROWDSEC_PREFS=/etc/apt/preferences.d/crowdsec
CROWDSEC_PACKAGES="crowdsec crowdsec-firewall-bouncer-nftables"

ask_crowdsec() {
  # Enter keeps the current value, so clearing it needs a word of its own.
  SF_CROWDSEC_ALLOWLIST=$(ui_input "IPs/CIDRs CrowdSec must never ban, space-separated ('none' clears)" "${SF_CROWDSEC_ALLOWLIST:-}")
  [ "$SF_CROWDSEC_ALLOWLIST" != none ] || SF_CROWDSEC_ALLOWLIST=
}

validate_crowdsec() {
  local e
  for e in ${SF_CROWDSEC_ALLOWLIST:-}; do
    valid_ip_or_cidr "$e" || die "invalid SF_CROWDSEC_ALLOWLIST entry: $e (IP or CIDR)"
  done
}

plan_crowdsec() {
  echo "add CrowdSec's apt repository ($CROWDSEC_REPO, key checked by sha256)"
  echo "install $CROWDSEC_PACKAGES, collections linux and sshd"
  echo "never ban: ${SF_CROWDSEC_ALLOWLIST:-(nothing listed)}"
}

# Adds the repository; dies before writing anything when the key is not the pinned one.
crowdsec_repo() {
  local key
  if ! { [ -f "$CROWDSEC_KEYRING" ] && sha256sum "$CROWDSEC_KEYRING" | grep -q "^$CROWDSEC_KEY_SHA256 "; }; then
    apt_get install ca-certificates curl
    key=$(mktemp)
    curl -fsSL --retry 3 -o "$key" "$CROWDSEC_REPO/gpgkey" || die "cannot download the CrowdSec repository key"
    sha256sum "$key" | grep -q "^$CROWDSEC_KEY_SHA256 " ||
      die "CrowdSec repository key mismatch ($CROWDSEC_REPO/gpgkey): expected sha256 $CROWDSEC_KEY_SHA256"
    install -d -m 755 "${CROWDSEC_KEYRING%/*}"
    install -m 644 "$key" "$CROWDSEC_KEYRING"
    rm -f "$key"
  fi
  # packagecloud has no "resolute" suite; the noble packages are static Go binaries.
  put_file "$CROWDSEC_SOURCE" <<CONF
Types: deb
URIs: $CROWDSEC_REPO/ubuntu
Suites: noble
Components: main
Signed-By: $CROWDSEC_KEYRING
CONF
  put_file "$CROWDSEC_PREFS" <<CONF
Package: *
Pin: origin packagecloud.io
Pin-Priority: -1

Package: $CROWDSEC_PACKAGES
Pin: origin packagecloud.io
Pin-Priority: 990
CONF
}

crowdsec_allowlisted() { cscli allowlists inspect server-forge -o raw | awk -F, '$1 == "server-forge" { print $3 }'; }

# The allowlist "server-forge" holds exactly SF_CROWDSEC_ALLOWLIST; other allowlists are not touched.
crowdsec_sync_allowlist() {
  local e have
  cscli allowlists inspect server-forge >/dev/null 2>&1 || cscli allowlists create server-forge -d server-forge
  have=$(crowdsec_allowlisted)
  for e in ${SF_CROWDSEC_ALLOWLIST:-}; do
    grep -qxF -- "$e" <<<"$have" || cscli allowlists add server-forge "$e"
  done
  for e in $have; do
    [[ " ${SF_CROWDSEC_ALLOWLIST:-} " == *" $e "* ]] || cscli allowlists remove server-forge "$e"
  done
}

apply_crowdsec() {
  local c
  crowdsec_repo
  if ! dpkg-query -W -f '${db:Status-Status}' $CROWDSEC_PACKAGES 2>/dev/null | grep -qx 'installedinstalled'; then
    apt-get update -q
    # shellcheck disable=SC2086
    apt_get install $CROWDSEC_PACKAGES
  fi
  for c in crowdsecurity/linux crowdsecurity/sshd; do
    cscli collections list -o raw | grep -q "^$c,enabled" && continue
    cscli hub update
    cscli collections install "$c"
    systemctl reload crowdsec 2>/dev/null || systemctl restart crowdsec
  done
  systemctl enable --now crowdsec crowdsec-firewall-bouncer
  crowdsec_sync_allowlist
}

doctor_crowdsec() {
  doctor_check "crowdsec active" systemctl is-active crowdsec
  doctor_check "firewall bouncer active" systemctl is-active crowdsec-firewall-bouncer
  doctor_check "bouncer registered with CrowdSec" bash -c 'cscli bouncers list -o raw | grep -q crowdsec-firewall-bouncer'
  doctor_check "sshd collection installed" bash -c 'cscli collections list -o raw | grep -q "^crowdsecurity/sshd,enabled"'
}

uninstall_crowdsec() {
  # shellcheck disable=SC2086
  apt_get purge $CROWDSEC_PACKAGES
  nft delete table ip crowdsec 2>/dev/null || true # purge removes them; this is for leftovers
  nft delete table ip6 crowdsec6 2>/dev/null || true
  rm -f "$CROWDSEC_SOURCE" "$CROWDSEC_PREFS" "$CROWDSEC_KEYRING"
  apt-get update -q || true
}
