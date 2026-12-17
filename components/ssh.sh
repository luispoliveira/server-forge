# shellcheck shell=bash
DESCRIPTION="SSH hardening: keys only, no root, custom port (sshd_config.d drop-in)"
PROFILES="minimal web docker-host db"
KEYS="SF_SSH_PORT"

SSH_DROPIN=/etc/ssh/sshd_config.d/00-server-forge.conf # sorts before 50-cloud-init.conf; sshd keeps the first value

defaults_ssh() { : "${SF_SSH_PORT:=2222}"; }

ask_ssh() { SF_SSH_PORT=$(ui_input "SSH port" "$SF_SSH_PORT"); }

validate_ssh() {
  valid_port "$SF_SSH_PORT" || die "invalid SF_SSH_PORT: $SF_SSH_PORT"
  [ -n "${SF_ADMIN_USER:-}" ] || die "SF_ADMIN_USER is required (the only user allowed over SSH)"
}

# No KexAlgorithms/Ciphers/MACs: OpenSSH 9.6+/10.x defaults already prefer post-quantum hybrids; a pinned list goes stale.
ssh_dropin() {
  cat <<CONF
# Managed by server-forge. Edit the answers and run: server-forge install
Port $SF_SSH_PORT
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
AllowUsers $SF_ADMIN_USER
MaxAuthTries 3
X11Forwarding no
ClientAliveInterval 300
ClientAliveCountMax 2
LogLevel VERBOSE
CONF
}

plan_ssh() {
  if [ "$(cat "$SSH_DROPIN" 2>/dev/null)" = "$(ssh_dropin)" ]; then echo "drop-in up to date"; return; fi
  echo "write $SSH_DROPIN: port $(current_ssh_port) -> $SF_SSH_PORT, keys only, no root, only $SF_ADMIN_USER"
  echo "reload sshd; on a terminal, ask you to test the login before closing the old port"
}

# Ubuntu 24.04+: sshd-socket-generator turns Port into ssh.socket ListenStream on daemon-reload.
reload_sshd() {
  systemctl daemon-reload
  if systemctl is-enabled --quiet ssh.socket 2>/dev/null; then
    systemctl restart ssh.socket
    systemctl try-restart ssh.service
  else
    systemctl reload-or-restart ssh.service
  fi
}

# Public: any ALLOW line for the port. Private (public SSH closed by tailscale): the tailscale0 rule.
ssh_port_allowed() {
  if state_has ssh-private; then ufw_allows "$(ssh_ufw_rule "$SF_SSH_PORT")"; else ufw status | grep -Eq "^$SF_SSH_PORT/tcp +ALLOW"; fi
}

# The address to test the login on: the tailnet IPv4 while public SSH is closed.
ssh_login_host() {
  local h
  if state_has ssh-private; then h=$(tailscale ip -4 2>/dev/null | head -1 || true); else h=$(hostname -I 2>/dev/null | awk '{print $1}'); fi
  printf '%s' "${h:-<server>}"
}

apply_ssh() {
  local old_port old_rule prev= home host
  home=$(admin_home "$SF_ADMIN_USER")
  [ -n "$home" ] && [ -n "$(awk 'NF' "$home/.ssh/authorized_keys" 2>/dev/null)" ] ||
    die "refusing: $SF_ADMIN_USER has no SSH key, the new config would lock you out"
  if ufw status 2>/dev/null | grep -q "Status: active" && ! ssh_port_allowed; then
    die "refusing: the firewall is active and does not allow $SF_SSH_PORT/tcp (add the ufw component or: ufw allow $(ssh_ufw_rule "$SF_SSH_PORT"))"
  fi
  old_port=$(current_ssh_port)

  if [ "$(cat "$SSH_DROPIN" 2>/dev/null)" != "$(ssh_dropin)" ]; then
    [ -f "$SSH_DROPIN" ] && prev=$(cat "$SSH_DROPIN")
    ssh_dropin >"$SSH_DROPIN"
    if ! sshd -t; then
      if [ -n "$prev" ]; then printf '%s\n' "$prev" >"$SSH_DROPIN"; else rm -f "$SSH_DROPIN"; fi
      die "sshd -t rejected the config; nothing changed"
    fi
    reload_sshd
    if [ -n "${SF_INTERACTIVE:-}" ]; then
      host=$(ssh_login_host)
      printf '\nKeep this session open. In a NEW terminal run:\n  ssh -p %s %s@%s\n' "$SF_SSH_PORT" "$SF_ADMIN_USER" "$host" >&3
      if ! ui_confirm "Did the login work?"; then
        if [ -n "$prev" ]; then printf '%s\n' "$prev" >"$SSH_DROPIN"; else rm -f "$SSH_DROPIN"; fi
        reload_sshd
        die "login not confirmed: SSH config rolled back, port $old_port still open"
      fi
    fi
  fi

  old_rule=$(ssh_ufw_rule "$old_port")
  if [ "$old_port" != "$SF_SSH_PORT" ] && state_has "ufw-rule $old_rule"; then
    # shellcheck disable=SC2086 # a rule is several ufw words
    ufw delete allow $old_rule
    state_del "ufw-rule $old_rule"
  fi
}

doctor_ssh() {
  local eff
  eff=$(sshd -T 2>/dev/null)
  doctor_check "SSH port is $SF_SSH_PORT" grep -qx "port $SF_SSH_PORT" <<<"$eff"
  doctor_check "root login disabled" grep -qx "permitrootlogin no" <<<"$eff"
  doctor_check "password login disabled" grep -qx "passwordauthentication no" <<<"$eff"
  doctor_check "sshd listening on $SF_SSH_PORT" bash -c "ss -tln | grep -q ':$SF_SSH_PORT '"
}
