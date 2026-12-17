# shellcheck shell=bash
DESCRIPTION="Firewall (UFW): deny incoming, allow SSH and listed ports"
PROFILES="minimal web docker-host db"
KEYS="SF_UFW_ALLOW"

defaults_ufw() { : "${SF_SSH_PORT:=2222}"; }

ask_ufw() {
  SF_UFW_ALLOW=$(ui_input "Extra ports to open, space-separated (e.g. 80/tcp 443/tcp)" "${SF_UFW_ALLOW:-}")
}

validate_ufw() {
  local r
  valid_port "$SF_SSH_PORT" || die "invalid SF_SSH_PORT: $SF_SSH_PORT"
  for r in ${SF_UFW_ALLOW:-}; do
    [[ $r =~ ^([0-9]{1,5})(/(tcp|udp))?$ ]] && valid_port "${BASH_REMATCH[1]}" || die "invalid SF_UFW_ALLOW entry: $r (use port/tcp or port/udp)"
  done
}

# One rule per line; the SSH rules may contain spaces (on tailscale0 while public SSH is closed).
ufw_rules() { printf '%s\n' "$(ssh_ufw_rule "$(current_ssh_port)")" "$(ssh_ufw_rule "$SF_SSH_PORT")" ${SF_UFW_ALLOW:-} | awk '!seen[$0]++'; }

plan_ufw() {
  echo "default deny incoming, allow outgoing"
  echo "allow: $(ufw_rules | paste -sd, - | sed 's/,/, /g') (the current SSH port stays open until ssh confirms the new one)"
}

apply_ufw() {
  local r
  apt_get install ufw
  ufw default deny incoming
  ufw default allow outgoing
  while IFS= read -r r; do
    if ! ufw_allows "$r"; then
      # shellcheck disable=SC2086 # a rule is several ufw words
      ufw allow $r
      state_add "ufw-rule $r" # only rules we added are ever deleted
    fi
  done < <(ufw_rules)
  ufw --force enable
}

doctor_ufw() {
  doctor_check "firewall active" bash -c 'ufw status | grep -q "Status: active"'
  doctor_check "firewall denies incoming by default" bash -c 'ufw status verbose | grep -q "deny (incoming)"'
  if state_has ssh-private; then
    doctor_check "firewall allows SSH port $SF_SSH_PORT/tcp on tailscale0" ufw_allows "$(ssh_ufw_rule "$SF_SSH_PORT")"
  else
    doctor_check "firewall allows SSH port $SF_SSH_PORT/tcp" bash -c "ufw status | grep -Eq '^$SF_SSH_PORT/tcp +ALLOW'"
  fi
}
