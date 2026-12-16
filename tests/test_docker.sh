#!/usr/bin/env bash
# docker: official repository, ports on localhost by default, foreign setup refused, admin in group docker, uninstall.
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
make_answers

# only_local PORT: something listens on PORT and every listener is on 127.0.0.1
only_local() { local l; l=$(ss -ltnH "sport = :$1" | awk '{print $4}'); [ -n "$l" ] && ! grep -qv '^127\.0\.0\.1:' <<<"$l"; }
DJ=/etc/docker/daemon.json
SRC=/etc/apt/sources.list.d/docker.sources

echo "docker: validation"
check_out "missing admin refused" 'alice|admin' inst docker
check_not "missing admin exits non-zero" inst docker
mkdir -p /etc/docker && printf '{"data-root":"/srv/docker"}\n' > "$DJ"
check_out "foreign daemon.json named" 'daemon.json' inst "admin-user docker"
check "foreign daemon.json unchanged" grep -q '"data-root":"/srv/docker"' "$DJ"
rm -f "$DJ"
apt-get update -q >/dev/null; apt-get install -y -q --no-install-recommends docker.io >/dev/null 2>&1
check_out "docker.io named" 'docker\.io' inst "admin-user docker"
check "docker.io still installed" installed docker.io
check_not "docker-ce not installed" installed docker-ce
check_not "no docker source written" test -e "$SRC"
apt-get purge -y -q docker.io containerd runc >/dev/null 2>&1; apt-get autoremove -y -q --purge >/dev/null 2>&1
rm -f "$DJ"

echo "docker: key mismatch"
apply_bad_key() { DOCKER_KEY_SHA256=0000 bash -c 'set -euo pipefail; . /src/lib/common.sh; . /src/components/docker.sh; SF_ADMIN_USER=alice apply_docker'; }
check_out "mismatch names the key" 'key' apply_bad_key
check_not "mismatch fails" apply_bad_key
check_not "no source left after mismatch" test -e "$SRC"

echo "docker: plan"
check_out "plan warns about the docker group" 'root without a password' bash -c "{ cat /root/answers.env; echo 'SF_COMPONENTS=\"admin-user docker\"'; } > /var/tmp/pl.env; $SF plan --yes --config /var/tmp/pl.env"

echo "docker: install"
check "install exits 0" inst "admin-user docker"
check "docker-ce installed" installed docker-ce
check "compose v2" docker compose version
check "docker enabled" systemctl is-enabled docker
check "docker active" systemctl is-active docker
check "source from download.docker.com" grep -q 'download.docker.com/linux/ubuntu' "$SRC"
check "admin in group docker" bash -c 'id -nG alice | grep -qw docker'

echo "docker: ports on localhost"
docker pull -q busybox >/dev/null
docker run -d --name sf-bridge -p 8080:80 busybox sleep 600 >/dev/null
docker network create sf-net >/dev/null
docker run -d --name sf-user --network sf-net -p 8081:80 busybox sleep 600 >/dev/null
sleep 2
check "default bridge publishes on 127.0.0.1 only" only_local 8080
check "user-defined network publishes on 127.0.0.1 only" only_local 8081
check "local log driver" test "$(docker info --format '{{.LoggingDriver}}')" = local
docker rm -f sf-bridge sf-user >/dev/null; docker network rm sf-net >/dev/null

echo "docker: idempotence"
md5sum "$DJ" "$SRC" /etc/apt/keyrings/docker.asc > /var/tmp/sums1; cp /var/lib/server-forge/state /var/tmp/state1
check "second run exits 0" inst "admin-user docker"
check "docker files unchanged" md5sum -c --quiet /var/tmp/sums1
check "state unchanged" diff -q /var/lib/server-forge/state /var/tmp/state1

echo "docker: doctor"
check "doctor passes" "$SF" doctor
cp "$DJ" /var/tmp/dj; printf '{}\n' > "$DJ"
check_out "doctor flags daemon.json drift" 'FAIL.*daemon.json' "$SF" doctor
cp /var/tmp/dj "$DJ"
gpasswd -d alice docker >/dev/null
check_out "doctor flags admin outside group docker" 'FAIL.*group docker' "$SF" doctor
usermod -aG docker alice

echo "docker: uninstall"
docker volume create sf-data >/dev/null
check "uninstall exits 0" "$SF" uninstall docker
check_not "docker-ce removed" installed docker-ce
check_not "source removed" test -e "$SRC"
check_not "key removed" test -e /etc/apt/keyrings/docker.asc
check_not "daemon.json removed" test -e "$DJ"
check "named volume kept" test -d /var/lib/docker/volumes/sf-data
check_not "component left the state" grep -qx 'component docker' /var/lib/server-forge/state
done_tests
