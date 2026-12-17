# shellcheck shell=bash
DESCRIPTION="PM2 for the admin's Node apps (Node 26 from server-shell), started at boot"
PROFILES="web"
KEYS=""

# Node is server-shell's (mise, its config.toml); server-forge adds PM2 in a conf.d file of its own.
node_home() { admin_home "$SF_ADMIN_USER"; }
node_conf() { echo "$(node_home)/.config/mise/conf.d/server-forge.toml"; }
node_unit() { echo "/etc/systemd/system/pm2-$SF_ADMIN_USER.service"; }

# server-shell is skipped in this run (no terminal, not installed): no Node, so no PM2 either.
skip_node() {
  local r
  r=$(skip_server_shell) || return 1
  echo "needs server-shell for Node, which is skipped: $r"
}

validate_node() {
  server_shell_installed || [[ ${SELECTED:-} == *" server-shell "* ]] ||
    die "node needs server-shell (Node comes from its mise): select server-shell too"
  need_admin node
}

plan_node() {
  echo "PM2 as a mise tool for $SF_ADMIN_USER (~/.config/mise/conf.d/server-forge.toml); server-shell's config unchanged"
  echo "unit pm2-$SF_ADMIN_USER.service (through mise's shims): resurrects saved apps at boot ('pm2 save' to keep them)"
}

# The shape of PM2's own startup unit, but through mise's shims, so a new Node or PM2 version does not break it.
node_unit_text() {
  local h shims
  h=$(node_home) shims=$(node_home)/.local/share/mise/shims
  cat <<UNIT
# server-forge: PM2 for $SF_ADMIN_USER. Removed by 'server-forge uninstall node'.
[Unit]
Description=PM2 process manager for $SF_ADMIN_USER
Documentation=https://pm2.keymetrics.io/
After=network.target

[Service]
Type=forking
User=$SF_ADMIN_USER
LimitNOFILE=infinity
LimitNPROC=infinity
LimitCORE=infinity
Environment=PATH=$shims:$h/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
Environment=PM2_HOME=$h/.pm2
WorkingDirectory=$h
PIDFile=$h/.pm2/pm2.pid
Restart=on-failure
ExecStart=$shims/pm2 resurrect
ExecReload=$shims/pm2 reload all
ExecStop=$shims/pm2 kill

[Install]
WantedBy=multi-user.target
UNIT
}

# Where mise has the PM2 the config asks for; empty when it is not installed.
node_pm2() { as_admin 'cd / && "$HOME"/.local/bin/mise where npm:pm2' 2>/dev/null || true; }

apply_node() {
  local conf unit before pm2
  conf=$(node_conf) unit=$(node_unit)
  runuser -u "$SF_ADMIN_USER" -- mkdir -p "${conf%/*}"
  printf '# server-forge: PM2 (pm2-%s.service). Removed by '\''server-forge uninstall node'\''.\n[tools]\n"npm:pm2" = "latest"\n' \
    "$SF_ADMIN_USER" | put_file "$conf"
  chown "$SF_ADMIN_USER:" "$conf"
  pm2=$(node_pm2)
  # From /, so no project config applies; installs PM2 (and Node, if server-shell's is missing).
  as_admin 'cd / && "$HOME"/.local/bin/mise install'
  before=$(cat "$unit" 2>/dev/null || true)
  node_unit_text | put_file "$unit"
  systemctl daemon-reload
  systemctl enable "pm2-$SF_ADMIN_USER"
  if [ "$pm2" != "$(node_pm2)" ] && systemctl is-active -q "pm2-$SF_ADMIN_USER"; then
    # Another PM2: as 'pm2 update' does, save what runs, so the restarted daemon (new PM2) brings it back.
    as_admin '"$HOME"/.local/share/mise/shims/pm2 save --force'
    systemctl restart "pm2-$SF_ADMIN_USER"
  elif [ "$before" != "$(cat "$unit")" ]; then systemctl restart "pm2-$SF_ADMIN_USER"
  else systemctl start "pm2-$SF_ADMIN_USER"; fi
}

# pm2 ping starts a daemon when none runs: only ping the unit's own, or a stopped unit could not start again.
node_ping() { systemctl is-active -q "pm2-$SF_ADMIN_USER" && as_admin '"$HOME"/.local/share/mise/shims/pm2 ping'; }

doctor_node() {
  doctor_check "pm2-$SF_ADMIN_USER enabled" systemctl is-enabled "pm2-$SF_ADMIN_USER"
  doctor_check "pm2-$SF_ADMIN_USER active" systemctl is-active "pm2-$SF_ADMIN_USER"
  doctor_check "pm2 ping (as $SF_ADMIN_USER)" node_ping
}

# Stopping the unit runs 'pm2 kill' (the apps stop). PM2 stays in mise's installs until 'mise prune'.
uninstall_node() {
  systemctl disable --now "pm2-$SF_ADMIN_USER" || true
  rm -f "$(node_unit)" "$(node_conf)"
  systemctl daemon-reload
}
