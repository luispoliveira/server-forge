# shellcheck shell=bash
# Terminal UI: gum when it can be had (pinned, sha256-checked), plain prompts on /dev/tty otherwise.
# Messages go to fd 3 (the real stdout, kept while component output goes to the log).

GUM_VERSION=2.0.2
GUM_SHA256_x86_64=d842e06d93dbed90af48cb8dd10698db6f22e331fc40346bb37bbc753109edc2
GUM_SHA256_arm64=8ebf8b54ec1e8c81f2bb58b59ff9b70998186a4d11375f0cf357b80e0ccfa1d5
UI=plain
GUM=

if [ -t 1 ]; then C_B=$'\e[1m' C_G=$'\e[32m' C_R=$'\e[31m' C_Y=$'\e[33m' C_D=$'\e[2m' C_0=$'\e[0m'; else C_B= C_G= C_R= C_Y= C_D= C_0=; fi

ui_title() { printf '\n%s%s%s\n' "$C_B" "$*" "$C_0" >&3; }
ui_info() { printf '%s\n' "$*" >&3; }
ui_warn() { printf '%s! %s%s\n' "$C_Y" "$*" "$C_0" >&3; }
# ui_line PASS|FAIL|OK|SKIP TEXT
ui_line() {
  local c=$C_G
  case $1 in FAIL) c=$C_R ;; WARN) c=$C_Y ;; SKIP | INFO) c=$C_D ;; esac
  printf '%s%-4s%s %s\n' "$c" "$1" "$C_0" "$2" >&3
}

# ui_init: pick gum or plain. Only called for interactive runs.
ui_init() {
  [ "${SF_UI:-}" = plain ] && return
  if command -v gum >/dev/null 2>&1; then GUM=gum UI=gum; return; fi
  local cache=$SF_ROOT/.cache arch sha url
  if [ -x "$cache/gum" ]; then GUM=$cache/gum UI=gum; return; fi
  case $(uname -m) in
    x86_64) arch=x86_64 sha=$GUM_SHA256_x86_64 ;;
    aarch64 | arm64) arch=arm64 sha=$GUM_SHA256_arm64 ;;
    *) arch= ;;
  esac
  url=${SF_GUM_URL:-https://github.com/charmbracelet/gum/releases/download/v$GUM_VERSION/gum_${GUM_VERSION}_Linux_$arch.tar.gz}
  mkdir -p "$cache"
  if [ -n "$arch" ] && curl -fsSL --max-time 60 -o "$cache/gum.tgz" "$url" 2>/dev/null &&
    printf '%s  %s\n' "$sha" "$cache/gum.tgz" | sha256sum -c --quiet - >/dev/null 2>&1 &&
    tar -xzf "$cache/gum.tgz" -C "$cache" --strip-components=1 "gum_${GUM_VERSION}_Linux_$arch/gum" 2>/dev/null; then
    rm -f "$cache/gum.tgz"
    GUM=$cache/gum UI=gum
  else
    rm -f "$cache/gum.tgz" "$cache/gum"
    ui_warn "gum unavailable, using plain prompts"
  fi
}

_tty_read() { # _tty_read [-s]: one line from the terminal; dies on EOF
  local ans
  IFS= read -r "$@" ans </dev/tty || die "no answer (terminal closed)"
  [ "${1:-}" = -s ] && printf '\n' >/dev/tty
  printf '%s' "$ans"
}

# ui_input PROMPT DEFAULT [secret]
ui_input() {
  local p=$1 def=$2 ans
  if [ "$UI" = gum ]; then
    if [ "${3:-}" = secret ]; then ans=$("$GUM" input --password --header "$p" </dev/tty) || die "cancelled"
    else ans=$("$GUM" input --header "$p" --value "$def" --width 0 </dev/tty) || die "cancelled"; fi
    printf '%s' "${ans:-$def}"
    return
  fi
  if [ "${3:-}" = secret ]; then
    printf '%s: ' "$p" >/dev/tty
    _tty_read -s
  else
    printf '%s [%s]: ' "$p" "$def" >/dev/tty
    ans=$(_tty_read)
    printf '%s' "${ans:-$def}"
  fi
}

# ui_confirm PROMPT: exit 0 for yes. Default yes.
ui_confirm() {
  if [ "$UI" = gum ]; then "$GUM" confirm "$1" </dev/tty >/dev/tty; return; fi
  local ans
  printf '%s [Y/n]: ' "$1" >/dev/tty
  ans=$(_tty_read)
  case $ans in '' | y | Y | yes) return 0 ;; *) return 1 ;; esac
}

# ui_choose HEADER DEFAULT OPTION...: one option
ui_choose() {
  local h=$1 def=$2 ans o; shift 2
  if [ "$UI" = gum ]; then "$GUM" choose --header "$h" --selected "$def" "$@" </dev/tty || die "cancelled"; return; fi
  printf '%s (%s)\n' "$h" "$*" >/dev/tty
  while :; do
    printf '  choice [%s]: ' "$def" >/dev/tty
    ans=$(_tty_read); ans=${ans:-$def}
    for o in "$@"; do [ "$o" = "$ans" ] && { printf '%s' "$ans"; return; }; done
    printf '  not an option: %s\n' "$ans" >/dev/tty
  done
}

# ui_choose_multi HEADER "DEFAULTS" OPTION...: space-separated selection
ui_choose_multi() {
  local h=$1 def=$2 ans o ok; shift 2
  if [ "$UI" = gum ]; then
    ans=$("$GUM" choose --no-limit --header "$h" --selected "${def// /,}" "$@" </dev/tty) || die "cancelled"
    printf '%s' "$ans" | tr '\n' ' ' | sed 's/ $//'
    return
  fi
  printf '%s (%s)\n' "$h" "$*" >/dev/tty
  while :; do
    printf '  names separated by spaces [%s]: ' "$def" >/dev/tty
    ans=$(_tty_read); ans=${ans:-$def}; ok=1
    for o in $ans; do [[ " $* " == *" $o "* ]] || { printf '  not an option: %s\n' "$o" >/dev/tty; ok=; }; done
    [ -n "$ok" ] && { printf '%s' "$ans"; return; }
  done
}
