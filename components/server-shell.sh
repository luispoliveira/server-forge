# shellcheck shell=bash
DESCRIPTION="server-shell (zsh, prompt, CLI tools) for the admin user"
PROFILES="web docker-host db"
KEYS=""

# Overridable for tests (a stub installer); not an answer key.
: "${SF_SERVER_SHELL_URL:=https://raw.githubusercontent.com/luispoliveira/server-shell/master/tools/install.sh}"

# as_admin [--pty] CMD: CMD in the admin's login shell (its HOME and PATH). runuser -c starts a new session without
# a terminal; --pty gives it one of its own (sudo needs one to ask for the password), not root's terminal.
as_admin() { local o=(); [ "$1" != --pty ] || { o=(--pty); shift; }; runuser "${o[@]}" -l "$SF_ADMIN_USER" -c "$1"; }
server_shell_installed() { state_has "component server-shell"; }

# Its apt packages need the admin's sudo password, so the first install needs someone at a terminal.
skip_server_shell() {
  server_shell_installed || [ -n "${SF_INTERACTIVE:-}" ] && return 1
  echo "needs a terminal ($SF_ADMIN_USER's sudo password): run 'server-forge install' on a terminal to add it"
}

validate_server_shell() { need_admin server-shell; }

plan_server_shell() {
  if server_shell_installed && [ -n "${SF_UPDATE:-}" ]; then echo "run 'server-shell update' as $SF_ADMIN_USER"
  elif server_shell_installed; then echo "already installed; nothing to do ('server-forge update' updates it)"
  else echo "run server-shell's install.sh as $SF_ADMIN_USER (--profile server); sudo asks for $SF_ADMIN_USER's password"; fi
}

apply_server_shell() {
  # server-shell update pulls upstream: only on server-forge update, so a second install changes no file.
  if server_shell_installed; then
    [ -z "${SF_UPDATE:-}" ] || as_admin '"$HOME"/.local/bin/server-shell update'
    return 0
  fi
  # On the terminal as well as in the log: it asks questions there.
  as_admin --pty "s=\$(curl -fsSL $(printf %q "$SF_SERVER_SHELL_URL")) && sh -c \"\$s\" server-shell --profile server" 2>&1 | tee /dev/fd/3
}

doctor_server_shell() {
  doctor_check "server-shell doctor (as $SF_ADMIN_USER)" as_admin '"$HOME"/.local/bin/server-shell doctor'
}

# Puts the admin's own dotfiles back; system packages stay (server-shell only prints the apt line).
uninstall_server_shell() { as_admin '"$HOME"/.local/bin/server-shell uninstall'; }
