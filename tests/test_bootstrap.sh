#!/usr/bin/env bash
# Bootstrap: clone, link, args passed, second run pulls.
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
apt-get remove -y -qq git >/dev/null 2>&1   # bootstrap must install git itself
echo "bootstrap"
check_out "first run clones and runs list" 'base ' env SERVER_FORGE_REPO=/src bash /src/tools/install.sh list
check "clone exists" test -d /opt/server-forge/.git
check "git installed" command -v git
check "link points to clone" test "$(readlink -f /usr/local/sbin/server-forge)" = /opt/server-forge/bin/server-forge
check_out "second run pulls" 'pull|up to date|Already' env SERVER_FORGE_REPO=/src bash /src/tools/install.sh list
check_not "non-root refused" su nobody -s /bin/sh -c 'SERVER_FORGE_REPO=/src sh /src/tools/install.sh list'
done_tests
