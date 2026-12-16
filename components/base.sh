# shellcheck shell=bash
DESCRIPTION="Base packages, hostname, timezone, time sync (chrony)"
PROFILES="minimal web docker-host db"
KEYS="SF_HOSTNAME SF_TIMEZONE"

# apt-transport-https and software-properties-common are not needed on 24.04+ (deb822 sources, https built in).
BASE_PACKAGES="curl wget git vim htop tree unzip jq ca-certificates gnupg chrony"

defaults_base() {
  : "${SF_HOSTNAME:=$(hostname)}"
  : "${SF_TIMEZONE:=$(timedatectl show -p Timezone --value 2>/dev/null || echo Etc/UTC)}"
}

ask_base() {
  SF_HOSTNAME=$(ui_input "Hostname" "$SF_HOSTNAME")
  SF_TIMEZONE=$(ui_input "Timezone (e.g. Europe/Lisbon)" "$SF_TIMEZONE")
}

validate_base() {
  [[ $SF_HOSTNAME =~ ^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$ ]] || die "invalid hostname: $SF_HOSTNAME"
  [[ $SF_TIMEZONE != *..* ]] && [ -f "/usr/share/zoneinfo/$SF_TIMEZONE" ] || die "unknown timezone: $SF_TIMEZONE"
}

plan_base() {
  echo "apt upgrade, then install: $BASE_PACKAGES"
  [ "$(hostname)" = "$SF_HOSTNAME" ] || echo "hostname: $(hostname) -> $SF_HOSTNAME"
  echo "timezone: $SF_TIMEZONE; chrony enabled (replaces systemd-timesyncd)"
}

apply_base() {
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -q
  apt-get -y -q -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold upgrade
  # shellcheck disable=SC2086
  apt-get install -y -q $BASE_PACKAGES
  [ "$(hostname)" = "$SF_HOSTNAME" ] || hostnamectl set-hostname "$SF_HOSTNAME"
  grep -qw -- "$SF_HOSTNAME" /etc/hosts || printf '127.0.1.1 %s\n' "$SF_HOSTNAME" >>/etc/hosts
  timedatectl set-timezone "$SF_TIMEZONE"
  systemctl enable --now chrony
}

doctor_base() {
  if [ "$(systemctl show -p ConditionResult --value chrony 2>/dev/null)" = no ]; then
    ui_line SKIP "time sync: chrony skipped by its unit conditions (container: the host keeps the clock)"
  else
    doctor_check "time sync (chrony active)" systemctl is-active chrony
  fi
  doctor_check "timezone is $SF_TIMEZONE" test "$(timedatectl show -p Timezone --value)" = "$SF_TIMEZONE"
  doctor_check "hostname is $SF_HOSTNAME" test "$(hostname)" = "$SF_HOSTNAME"
}
