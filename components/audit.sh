# shellcheck shell=bash
DESCRIPTION="auditd rules and monthly lynis audit"
PROFILES="minimal web docker-host db"
KEYS=""

AUDIT_RULES=/etc/audit/rules.d/50-server-forge.rules
LYNIS_UNIT=/etc/systemd/system/server-forge-lynis
LYNIS_REPORT=/var/log/lynis-report.dat
LYNIS_CMD="/usr/sbin/lynis audit system --cronjob --quiet"

validate_audit() { :; } # no answers

# augenrules fails when the kernel refuses any one rule (e.g. no 32-bit arch for the last one); what matters is
# that every sf- key ended up loaded.
audit_load_rules() {
  local key loaded
  augenrules --load || echo "augenrules --load failed: checking what was loaded"
  loaded=$(auditctl -l)
  for key in $(grep -o 'sf-[a-z-]*$' "$SF_ROOT/components/audit.rules" | sort -u); do
    grep -q -- "$key" <<<"$loaded" || die "audit rules with key $key did not load (see: auditctl -l)"
  done
}

plan_audit() {
  echo "install auditd and lynis; write $AUDIT_RULES"
  echo "run lynis now (1-2 min) and every month (server-forge-lynis.timer)"
}

apply_audit() {
  apt_get install auditd lynis
  put_file "$AUDIT_RULES" <"$SF_ROOT/components/audit.rules"
  if in_container; then
    systemctl enable auditd # the kernel audit system is not available here
  else
    systemctl enable --now auditd
    audit_load_rules
  fi
  put_file "$LYNIS_UNIT.service" <<CONF
[Unit]
Description=server-forge monthly lynis audit

[Service]
Type=oneshot
Nice=19
ExecStart=$LYNIS_CMD
CONF
  put_file "$LYNIS_UNIT.timer" <<'CONF'
[Unit]
Description=server-forge monthly lynis audit

[Timer]
OnCalendar=monthly
Persistent=true
RandomizedDelaySec=1h

[Install]
WantedBy=timers.target
CONF
  systemctl daemon-reload
  systemctl disable --now lynis.timer 2>/dev/null || true # the distro's daily one
  systemctl enable --now server-forge-lynis.timer
  $LYNIS_CMD
}

doctor_audit() {
  local idx age
  if in_container; then
    ui_line SKIP "auditd active: not available in a container"
    ui_line SKIP "auditd rules loaded: not available in a container"
  else
    doctor_check "auditd active" systemctl is-active auditd
    doctor_check "auditd rules loaded" bash -c 'auditctl -l | grep -q sf-'
  fi
  doctor_check "lynis timer enabled" systemctl is-enabled server-forge-lynis.timer
  idx=$(sed -n 's/^hardening_index=//p' "$LYNIS_REPORT" 2>/dev/null || true)
  if [ -z "$idx" ]; then
    doctor_warn "no lynis report yet (run: lynis audit system)"
    return 0
  fi
  age=$((($(date +%s) - $(stat -c %Y "$LYNIS_REPORT")) / 86400))
  doctor_info "lynis hardening index $idx (report $age days old)"
  if [ "$age" -gt 40 ]; then doctor_warn "lynis report is older than 40 days"; fi
}

uninstall_audit() {
  systemctl disable --now server-forge-lynis.timer 2>/dev/null || true
  rm -f "$LYNIS_UNIT.service" "$LYNIS_UNIT.timer" "$AUDIT_RULES"
  systemctl daemon-reload
  in_container || augenrules --load || true
  apt_get remove auditd lynis # not purge: logs and reports stay
}
