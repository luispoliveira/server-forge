# shellcheck shell=bash
DESCRIPTION="Automatic security updates and reboots"
PROFILES="minimal web docker-host db"
KEYS="SF_UPGRADES_REBOOT SF_UPGRADES_REBOOT_TIME"

# Sorts after Ubuntu's 20auto-upgrades and 50unattended-upgrades, so these values win; theirs are never edited.
UPGRADES_DROPIN=/etc/apt/apt.conf.d/52server-forge-upgrades

defaults_unattended_upgrades() { : "${SF_UPGRADES_REBOOT:=yes}" "${SF_UPGRADES_REBOOT_TIME:=04:00}"; }

ask_unattended_upgrades() {
  SF_UPGRADES_REBOOT=$(ui_input "Reboot automatically when an update needs it (yes/no)" "$SF_UPGRADES_REBOOT")
  [ "$SF_UPGRADES_REBOOT" = yes ] || return 0
  SF_UPGRADES_REBOOT_TIME=$(ui_input "Reboot time (HH:MM, server timezone)" "$SF_UPGRADES_REBOOT_TIME")
}

validate_unattended_upgrades() {
  [[ $SF_UPGRADES_REBOOT =~ ^(yes|no)$ ]] || die "invalid SF_UPGRADES_REBOOT: $SF_UPGRADES_REBOOT (yes or no)"
  [[ $SF_UPGRADES_REBOOT_TIME =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]] || die "invalid SF_UPGRADES_REBOOT_TIME: $SF_UPGRADES_REBOOT_TIME (HH:MM)"
}

plan_unattended_upgrades() {
  echo "install unattended-upgrades; write $UPGRADES_DROPIN (security origins only, no mail)"
  if [ "$SF_UPGRADES_REBOOT" = yes ]; then echo "reboot automatically at $SF_UPGRADES_REBOOT_TIME when needed"
  else echo "no automatic reboot"; fi
}

apply_unattended_upgrades() {
  local reboot=false
  [ "$SF_UPGRADES_REBOOT" = yes ] && reboot=true
  apt_get install unattended-upgrades
  put_file "$UPGRADES_DROPIN" <<CONF
// Managed by server-forge. #clear drops the non-security origins of 50unattended-upgrades.
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
#clear Unattended-Upgrade::Allowed-Origins;
Unattended-Upgrade::Allowed-Origins {
  "\${distro_id}:\${distro_codename}-security";
  "\${distro_id}ESMApps:\${distro_codename}-apps-security";
  "\${distro_id}ESM:\${distro_codename}-infra-security";
};
Unattended-Upgrade::Automatic-Reboot "$reboot";
Unattended-Upgrade::Automatic-Reboot-Time "$SF_UPGRADES_REBOOT_TIME";
#clear Unattended-Upgrade::Mail;
CONF
  systemctl enable --now apt-daily.timer apt-daily-upgrade.timer
}

doctor_unattended_upgrades() {
  doctor_check "unattended upgrades drop-in" test -f "$UPGRADES_DROPIN"
  doctor_check "unattended upgrades timers enabled" systemctl is-enabled apt-daily.timer apt-daily-upgrade.timer
  if [ -f /var/run/reboot-required ]; then
    doctor_warn "reboot required ($({ sort -u /var/run/reboot-required.pkgs 2>/dev/null || true; } | tr '\n' ' '))"
  fi
}

uninstall_unattended_upgrades() { rm -f "$UPGRADES_DROPIN"; }
