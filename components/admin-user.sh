# shellcheck shell=bash
DESCRIPTION="Admin user: sudo with password, SSH keys"
PROFILES="minimal web docker-host db"
KEYS="SF_ADMIN_USER SF_ADMIN_PUBKEY"

ask_admin_user() {
  SF_ADMIN_USER=$(ui_input "Admin user (sudo, the only one allowed over SSH)" "${SF_ADMIN_USER:-}")
  SF_ADMIN_PUBKEY=$(ui_input "SSH public key for $SF_ADMIN_USER (empty: copy root's authorized_keys)" "${SF_ADMIN_PUBKEY:-}")
  if [ -z "$(secret_get ADMIN_PASSWORD)" ]; then
    SF_TYPED_PASSWORD=$(ui_input "Password for sudo (empty: generate one)" "" secret)
  fi
}

# Keys the admin ends up with: current ones, SF_ADMIN_PUBKEY, root's; no blanks, no duplicates.
admin_keys() {
  local home
  home=$(admin_home "$SF_ADMIN_USER")
  {
    [ -n "$home" ] && cat "$home/.ssh/authorized_keys" 2>/dev/null || true
    [ -n "${SF_ADMIN_PUBKEY:-}" ] && printf '%s\n' "$SF_ADMIN_PUBKEY"
    cat /root/.ssh/authorized_keys 2>/dev/null || true
  } | awk 'NF && !seen[$0]++'
}

validate_admin_user() {
  [ -n "${SF_ADMIN_USER:-}" ] || die "SF_ADMIN_USER is required"
  [[ $SF_ADMIN_USER =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] && [ "$SF_ADMIN_USER" != root ] || die "invalid admin user: $SF_ADMIN_USER"
  if [ -n "${SF_ADMIN_PUBKEY:-}" ]; then
    ssh-keygen -l -f /dev/stdin <<<"$SF_ADMIN_PUBKEY" >/dev/null 2>&1 || die "SF_ADMIN_PUBKEY is not a valid SSH public key"
  fi
  [ -n "$(admin_keys)" ] || die "no SSH key for $SF_ADMIN_USER: set SF_ADMIN_PUBKEY or put a key in /root/.ssh/authorized_keys"
}

plan_admin_user() {
  if id "$SF_ADMIN_USER" >/dev/null 2>&1; then echo "user $SF_ADMIN_USER exists: add to group sudo"
  else echo "create user $SF_ADMIN_USER (bash, group sudo, password from $SECRETS)"; fi
  echo "authorized_keys: $(admin_keys | wc -l) key(s)"
}

apply_admin_user() {
  local u=$SF_ADMIN_USER home keys
  keys=$(admin_keys) # before the user exists, so it is read once
  if ! id "$u" >/dev/null 2>&1; then
    useradd -m -s /bin/bash -G sudo "$u"
  elif ! id -nG "$u" | grep -qw sudo; then
    usermod -aG sudo "$u"
  fi
  if [ -n "${SF_SECRET_NEW:-}" ]; then
    printf '%s:%s\n' "$u" "$(secret_get ADMIN_PASSWORD)" | chpasswd
  fi
  home=$(admin_home "$u")
  install -d -m 700 -o "$u" -g "$(id -gn "$u")" "$home/.ssh"
  if [ "$(cat "$home/.ssh/authorized_keys" 2>/dev/null)" != "$keys" ]; then
    printf '%s\n' "$keys" >"$home/.ssh/authorized_keys.tmp"
    mv "$home/.ssh/authorized_keys.tmp" "$home/.ssh/authorized_keys"
  fi
  chown "$u:$(id -gn "$u")" "$home/.ssh/authorized_keys"
  chmod 600 "$home/.ssh/authorized_keys"
}

doctor_admin_user() {
  local home
  home=$(admin_home "$SF_ADMIN_USER")
  doctor_check "admin user $SF_ADMIN_USER exists" id "$SF_ADMIN_USER"
  doctor_check "admin user in group sudo" bash -c "id -nG '$SF_ADMIN_USER' | grep -qw sudo"
  doctor_check "admin has SSH keys" test -s "$home/.ssh/authorized_keys"
  doctor_check "admin authorized_keys is 0600" test "$(stat -c %a "$home/.ssh/authorized_keys" 2>/dev/null)" = 600
}
