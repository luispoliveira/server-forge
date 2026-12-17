# shellcheck shell=bash
DESCRIPTION="Tailscale: join a tailnet; optionally SSH only through it"
PROFILES=""
KEYS="SF_TAILSCALE_CLOSE_SSH"
# SF_TAILSCALE_AUTHKEY (environment, --config or asked hidden) is used once to join and never written anywhere.

# Tailscale's package signing key (fingerprint 2596 A99E AAB3 3821 893C 0A79 458C A832 957F 5868), the same file for
# every suite. Overridable only for the mismatch test; no answer key can set it.
: "${TAILSCALE_KEY_SHA256:=3e03dacf222698c60b8e2f990b809ca1b3e104de127767864284e6c228f1fb39}"
TAILSCALE_REPO=https://pkgs.tailscale.com/stable/ubuntu
TAILSCALE_KEYRING=/etc/apt/keyrings/tailscale.gpg
TAILSCALE_SOURCE=/etc/apt/sources.list.d/tailscale.sources

tailscale_joined() { tailscale status --json 2>/dev/null | grep -Eq '"BackendState": *"Running"'; }
tailscale_suite() { sed -n 's/^VERSION_CODENAME=//p' "${SF_OS_RELEASE:-/etc/os-release}" | tr -d '"'; } # noble, resolute
# Any public rule for the port, with or without /tcp (e.g. a hand-made "ufw allow 2222").
tailscale_public_closed() { ! ufw show added 2>/dev/null | grep -Eqx "ufw allow $SF_SSH_PORT(/tcp)?"; }
# This run reopens public SSH: it must work with the node out of the tailnet (expired key, logged out), from the
# provider's console, without an auth key.
tailscale_reopening() { [ "$SF_TAILSCALE_CLOSE_SSH" = no ] && state_has ssh-private; }

defaults_tailscale() { : "${SF_TAILSCALE_CLOSE_SSH:=no}"; }

ask_tailscale() {
  SF_TAILSCALE_CLOSE_SSH=$(ui_input "Close public SSH, so SSH works only through the tailnet (yes/no)" "$SF_TAILSCALE_CLOSE_SSH")
  if [ -z "${SF_TAILSCALE_AUTHKEY:-}" ] && ! tailscale_reopening && ! tailscale_joined; then
    SF_TAILSCALE_AUTHKEY=$(ui_input "Tailscale auth key (used once to join, not saved)" "" secret)
  fi
}

validate_tailscale() {
  [[ $SF_TAILSCALE_CLOSE_SSH =~ ^(yes|no)$ ]] || die "invalid SF_TAILSCALE_CLOSE_SSH: $SF_TAILSCALE_CLOSE_SSH (yes or no)"
  [ -n "${SF_TAILSCALE_AUTHKEY:-}" ] || tailscale_reopening || tailscale_joined ||
    die "SF_TAILSCALE_AUTHKEY is required to join the tailnet (an auth key from the Tailscale admin console; used once, never saved)"
  if [ "$SF_TAILSCALE_CLOSE_SSH" = yes ] && ! state_has ssh-private; then
    state_has "component ufw" || [[ ${SELECTED:-} == *" ufw "* ]] ||
      die "closing public SSH needs the ufw component (select ufw too)"
    [ -n "${SF_INTERACTIVE:-}" ] ||
      die "closing public SSH needs a login check on a terminal: run server-forge install without --yes"
  fi
}

plan_tailscale() {
  echo "add Tailscale's apt repository ($TAILSCALE_REPO, key checked by sha256), install tailscale"
  if tailscale_joined; then echo "already in the tailnet"
  elif [ -z "${SF_TAILSCALE_AUTHKEY:-}" ]; then echo "not in the tailnet and no auth key: no join (doctor fails until it joins)"
  else echo "join the tailnet with the auth key (used once, not saved)"; fi
  if [ "$SF_TAILSCALE_CLOSE_SSH" = yes ] && ! state_has ssh-private; then
    echo "close public SSH: allow $SF_SSH_PORT/tcp only on tailscale0, after you confirm a login over the tailnet"
  elif [ "$SF_TAILSCALE_CLOSE_SSH" = no ] && state_has ssh-private; then
    echo "reopen public SSH ($SF_SSH_PORT/tcp from anywhere), then drop the tailscale0 rule"
  elif state_has ssh-private; then
    echo "public SSH stays closed (SSH only on tailscale0)"
  fi
}

# Adds the repository; dies before writing anything when the key is not the pinned one.
tailscale_repo() {
  local key suite
  suite=$(tailscale_suite)
  if ! { [ -f "$TAILSCALE_KEYRING" ] && sha256sum "$TAILSCALE_KEYRING" | grep -q "^$TAILSCALE_KEY_SHA256 "; }; then
    apt_get install ca-certificates curl
    key=$(mktemp)
    curl -fsSL --retry 3 -o "$key" "$TAILSCALE_REPO/$suite.noarmor.gpg" || die "cannot download the Tailscale repository key"
    sha256sum "$key" | grep -q "^$TAILSCALE_KEY_SHA256 " ||
      die "Tailscale repository key mismatch ($TAILSCALE_REPO/$suite.noarmor.gpg): expected sha256 $TAILSCALE_KEY_SHA256"
    install -d -m 755 "${TAILSCALE_KEYRING%/*}"
    install -m 644 "$key" "$TAILSCALE_KEYRING"
    rm -f "$key"
  fi
  put_file "$TAILSCALE_SOURCE" <<CONF
Types: deb
URIs: $TAILSCALE_REPO
Suites: $suite
Components: main
Signed-By: $TAILSCALE_KEYRING
CONF
}

# The key goes through a 0600 temp file (tailscale up --auth-key=file:), never on a command line or in the log.
tailscale_join() {
  local f rc=0
  f=$(mktemp)
  printf '%s' "$SF_TAILSCALE_AUTHKEY" >"$f"
  tailscale up --auth-key="file:$f" --hostname="$(hostname)" || rc=$?
  rm -f "$f"
  [ "$rc" = 0 ] || die "tailscale up failed (check the auth key: it may be expired or already used)"
}

# Public SSH -> tailnet only. The public rule goes only after a confirmed login over the tailnet.
tailscale_close() {
  local t pub=$SF_SSH_PORT/tcp
  t=$(ssh_tailnet_rule "$SF_SSH_PORT")
  if ! ufw_allows "$t"; then
    # shellcheck disable=SC2086 # a rule is several ufw words
    ufw allow $t
    state_add "ufw-rule $t"
  fi
  printf '\nKeep this session open. In a NEW terminal, over the tailnet, run:\n  ssh -p %s %s@%s\n' \
    "$SF_SSH_PORT" "${SF_ADMIN_USER:-<admin>}" "$(tailscale ip -4 2>/dev/null | head -1 || echo '<tailnet IP>')" >&3
  if ! ui_confirm "Did the login over the tailnet work?"; then
    if state_has "ufw-rule $t"; then
      # shellcheck disable=SC2086
      ufw delete allow $t
      state_del "ufw-rule $t"
    fi
    die "login not confirmed: public SSH ($pub) left open"
  fi
  if state_has "ufw-rule $pub"; then
    ufw delete allow "$pub"
    state_del "ufw-rule $pub"
  elif ufw_allows "$pub"; then
    ui_warn "UFW allows $pub but server-forge did not add it: left in place (remove it with: ufw delete allow $pub)"
  fi
  state_add ssh-private
}

# Tailnet only -> public SSH. The public rule comes first, so a working path exists at every step.
tailscale_reopen() {
  local t pub=$SF_SSH_PORT/tcp
  t=$(ssh_tailnet_rule "$SF_SSH_PORT")
  if ! ufw_allows "$pub"; then
    ufw allow "$pub"
    state_add "ufw-rule $pub"
  fi
  state_del ssh-private
  if state_has "ufw-rule $t"; then
    # shellcheck disable=SC2086
    ufw delete allow $t
    state_del "ufw-rule $t"
  fi
}

apply_tailscale() {
  tailscale_repo
  if ! pkg_installed tailscale; then
    apt-get update -q
    apt_get install tailscale
  fi
  systemctl enable --now tailscaled
  ! tailscale_reopening || tailscale_reopen # first: reopening must not depend on the tailnet
  if ! tailscale_joined; then
    if [ -n "${SF_TAILSCALE_AUTHKEY:-}" ]; then tailscale_join
    else ui_warn "tailscale: not in the tailnet and no SF_TAILSCALE_AUTHKEY, join skipped (public SSH is open)"; fi
  fi
  if [ "$SF_TAILSCALE_CLOSE_SSH" = yes ] && ! state_has ssh-private; then tailscale_close; fi
}

doctor_tailscale() {
  doctor_check "tailscaled active" systemctl is-active tailscaled
  doctor_check "connected to the tailnet" tailscale_joined
  doctor_info "tailnet IPv4: $(tailscale ip -4 2>/dev/null | head -1)"
  if state_has ssh-private; then
    doctor_check "public SSH port $SF_SSH_PORT/tcp closed (SSH only through the tailnet)" tailscale_public_closed
  fi
}

uninstall_tailscale() {
  state_has ssh-private &&
    die "refusing: public SSH is closed (SSH only through the tailnet). Set SF_TAILSCALE_CLOSE_SSH=no and run server-forge install first"
  tailscale logout 2>/dev/null || true
  apt_get purge tailscale
  rm -f "$TAILSCALE_SOURCE" "$TAILSCALE_KEYRING"
  apt-get update -q || true
}
