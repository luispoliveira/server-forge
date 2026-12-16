#!/usr/bin/env bash
# Usage: tests/run.sh [tests/test_x.sh ...]   (BASE=ubuntu:26.04 to change the release)
# Builds the systemd test image and runs each test file in a fresh privileged container.
set -euo pipefail
cd "$(dirname "$0")/.."
base=${BASE:-ubuntu:24.04}
image=server-forge:test-${base#ubuntu:}
docker build -q --build-arg BASE="$base" -t "$image" . >/dev/null
[ $# -gt 0 ] || set -- tests/test_*.sh
failed=0
for t in "$@"; do
  echo "== $t ($base)"
  cid=$(docker run -d --privileged --cgroupns=host -v /sys/fs/cgroup:/sys/fs/cgroup:rw \
    --tmpfs /run --tmpfs /run/lock "$image")
  docker exec "$cid" systemctl is-system-running --wait >/dev/null 2>&1 || true
  docker exec "$cid" umount /etc/hostname # Docker bind-mounts it; hostnamectl needs to replace it as on a VM
  docker exec "$cid" bash "/src/$t" || failed=1
  docker rm -f "$cid" >/dev/null
done
exit "$failed"
