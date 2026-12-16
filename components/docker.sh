# shellcheck shell=bash
DESCRIPTION="Docker Engine and Compose v2, ports published on 127.0.0.1 by default"
PROFILES="docker-host"
KEYS=""

# Docker's repository key (download.docker.com/linux/ubuntu/gpg, fingerprint 9DC8 5822 9FC7 DD38 854A E2D8 8D81 803C 0EBF CD88).
# Overridable only for the mismatch test; no answer key can set it.
: "${DOCKER_KEY_SHA256:=1500c1f56fa9e26b9b8f42452a553675796ade0807cdce11975eb98170b3a570}"
DOCKER_REPO=https://download.docker.com/linux/ubuntu
DOCKER_KEYRING=/etc/apt/keyrings/docker.asc
DOCKER_SOURCE=/etc/apt/sources.list.d/docker.sources
DOCKER_DAEMON_JSON=/etc/docker/daemon.json
DOCKER_PACKAGES="docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin"
# Distro packages that conflict with Docker's (docs.docker.com/engine/install/ubuntu, "Uninstall old versions").
DOCKER_CONFLICTS="docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc"

# "ip" covers the default bridge only; Compose networks take default-network-opts.
docker_daemon_json() {
  cat <<'JSON'
{
  "ip": "127.0.0.1",
  "default-network-opts": {
    "bridge": {
      "com.docker.network.bridge.host_binding_ipv4": "127.0.0.1"
    }
  },
  "log-driver": "local"
}
JSON
}

docker_conflicts_installed() {
  local p
  for p in $DOCKER_CONFLICTS; do
    [ "$(dpkg-query -W -f '${db:Status-Status}' "$p" 2>/dev/null)" = installed ] && printf '%s ' "$p"
  done
  return 0
}

validate_docker() {
  local c
  need_admin docker
  if [ -e "$DOCKER_DAEMON_JSON" ] && ! cmp -s <(docker_daemon_json) "$DOCKER_DAEMON_JSON"; then
    die "$DOCKER_DAEMON_JSON exists with other settings: move it away (server-forge writes its own), then run again"
  fi
  c=$(docker_conflicts_installed)
  [ -z "$c" ] || die "distro Docker packages conflict with Docker's own: remove them first (apt-get purge ${c% }); /var/lib/docker is kept"
}

plan_docker() {
  echo "add Docker's apt repository ($DOCKER_REPO, key checked by sha256)"
  echo "install $DOCKER_PACKAGES"
  echo "$DOCKER_DAEMON_JSON: ports published without an address bind to 127.0.0.1; local log driver"
  echo "add $SF_ADMIN_USER to group docker (members can get root without a password)"
}

# Adds the repository; dies before writing anything when the key is not the pinned one.
docker_repo() {
  local key codename
  if ! { [ -f "$DOCKER_KEYRING" ] && sha256sum "$DOCKER_KEYRING" | grep -q "^$DOCKER_KEY_SHA256 "; }; then
    key=$(mktemp)
    curl -fsSL --retry 3 -o "$key" "$DOCKER_REPO/gpg" || die "cannot download the Docker repository key"
    sha256sum "$key" | grep -q "^$DOCKER_KEY_SHA256 " ||
      die "Docker repository key mismatch ($DOCKER_REPO/gpg): expected sha256 $DOCKER_KEY_SHA256"
    install -d -m 755 "${DOCKER_KEYRING%/*}"
    install -m 644 "$key" "$DOCKER_KEYRING"
    rm -f "$key"
  fi
  codename=$(sed -n 's/^VERSION_CODENAME=//p' /etc/os-release)
  put_file "$DOCKER_SOURCE" <<CONF
Types: deb
URIs: $DOCKER_REPO
Suites: $codename
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: $DOCKER_KEYRING
CONF
}

apply_docker() {
  local restart=
  docker_repo
  # Before the packages, so the first start already binds to 127.0.0.1.
  install -d -m 755 "${DOCKER_DAEMON_JSON%/*}"
  [ -f "$DOCKER_DAEMON_JSON" ] || restart=1
  docker_daemon_json | put_file "$DOCKER_DAEMON_JSON"
  # shellcheck disable=SC2086
  if [ "$({ dpkg-query -W -f '${db:Status-Status}\n' $DOCKER_PACKAGES 2>/dev/null || true; } | grep -cx installed)" != 5 ]; then
    apt-get update -q
    # shellcheck disable=SC2086
    apt_get install $DOCKER_PACKAGES
  fi
  systemctl enable --now docker
  # Docker that was already running (installed by hand, no daemon.json) reads the new file only on restart.
  [ -z "$restart" ] || systemctl restart docker
  id -nG "$SF_ADMIN_USER" | grep -qw docker || usermod -aG docker "$SF_ADMIN_USER"
}

doctor_docker() {
  doctor_check "docker active" systemctl is-active docker
  doctor_check "compose v2 answers" docker compose version
  doctor_check "admin $SF_ADMIN_USER in group docker" bash -c "id -nG '$SF_ADMIN_USER' | grep -qw docker"
  doctor_check "daemon.json publishes on 127.0.0.1" cmp -s <(docker_daemon_json) "$DOCKER_DAEMON_JSON"
}

# /var/lib/docker and /var/lib/containerd stay: images, volumes and containers are data.
uninstall_docker() {
  # shellcheck disable=SC2086
  apt_get purge $DOCKER_PACKAGES
  rm -f "$DOCKER_SOURCE" "$DOCKER_KEYRING" "$DOCKER_DAEMON_JSON"
  apt-get update -q || true
}
