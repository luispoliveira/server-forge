#!/bin/sh
# server-forge bootstrap. As root on a fresh Ubuntu 24.04/26.04 server:
#   sh -c "$(curl -fsSL https://raw.githubusercontent.com/luispoliveira/server-forge/main/tools/install.sh)"
# Arguments go to `server-forge` (default: install), e.g.
#   curl -fsSL …/tools/install.sh | sh -s -- install --yes --config answers.env
set -eu
REPO=${SERVER_FORGE_REPO:-https://github.com/luispoliveira/server-forge.git}
DIR=/opt/server-forge

[ "$(id -u)" = 0 ] || { echo "server-forge: run as root (sudo -i first)" >&2; exit 1; }
if ! command -v git >/dev/null 2>&1; then
  apt-get update -q && DEBIAN_FRONTEND=noninteractive apt-get install -y -q git >/dev/null
fi
if [ -d "$DIR/.git" ]; then
  git -C "$DIR" pull --ff-only
else
  git clone -q "$REPO" "$DIR"
fi
ln -sfn "$DIR/bin/server-forge" /usr/local/sbin/server-forge
[ $# -gt 0 ] || set -- install
exec "$DIR/bin/server-forge" "$@"
