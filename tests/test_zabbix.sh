#!/usr/bin/env bash
# zabbix-agent: agent 2 from repo.zabbix.com (7.0/8.0), answers, UFW 10050 from the server only, PSK, no downgrade.
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
make_answers

CONF=/etc/zabbix/zabbix_agent2.conf
SRC=/etc/apt/sources.list.d/zabbix.sources
KEY=/etc/apt/keyrings/zabbix.gpg
PSKF=/etc/zabbix/server-forge.psk
S1=192.0.2.10
S2=192.0.2.20
rule() { echo "ufw allow from $1 to any port 10050 proto tcp"; }
rules_10050() { ufw show added | grep -c ' 10050 '; }
version_is() { zabbix_agent2 -V | head -1 | grep -q " $1\."; }
# Zabbix's builds carry "+ubuntuXX.YY" in their version; Ubuntu's own do not.
from_zabbix() { dpkg-query -W -f '${Version}' zabbix-agent2 | grep -q '+ubuntu2[0-9]\.04'; }
conf_is() { grep -qx "$1" "$CONF"; }

echo "zabbix: validation"
check_out "missing server refused" 'SF_ZABBIX_SERVER' inst "zabbix-agent"
check_not "missing server exits non-zero" inst "zabbix-agent"
check_not "CIDR refused" inst "zabbix-agent" "SF_ZABBIX_SERVER=192.0.2.0/24"
check_not "name refused" inst "zabbix-agent" "SF_ZABBIX_SERVER=zabbix.example"
check_not "unknown version refused" inst "zabbix-agent" "SF_ZABBIX_SERVER=$S1" "SF_ZABBIX_VERSION=6.0"
check_not "bad PSK answer refused" inst "zabbix-agent" "SF_ZABBIX_SERVER=$S1" "SF_ZABBIX_PSK=maybe"
check_not "nothing installed" installed zabbix-agent2
check_not "no source written" test -e "$SRC"

echo "zabbix: key mismatch"
apply_bad_key() { ZABBIX_KEY_SHA256=0000 bash -c "set -euo pipefail; . /src/lib/common.sh; . /src/lib/ui.sh; exec 3>&1; . /src/components/zabbix-agent.sh; SF_ZABBIX_SERVER=$S1 SF_ZABBIX_VERSION=7.0 SF_ZABBIX_HOSTNAME=x SF_ZABBIX_PSK=no apply_zabbix_agent"; }
check_out "mismatch names the key" 'key' apply_bad_key
check_not "mismatch fails" apply_bad_key
check_not "no source left after mismatch" test -e "$SRC"

echo "zabbix: plan"
check_out "plan says PSK off is not encrypted" 'not encrypted' bash -c "{ cat /root/answers.env; echo 'SF_COMPONENTS=\"zabbix-agent\"'; echo SF_ZABBIX_SERVER=$S1; } > /var/tmp/pl.env; $SF plan --yes --config /var/tmp/pl.env"

echo "zabbix: install 7.0"
check "install exits 0" inst "ufw zabbix-agent" "SF_ZABBIX_SERVER=$S1"
check "agent 7.0" version_is 7.0
check "agent from repo.zabbix.com" from_zabbix
check "agent active" systemctl is-active zabbix-agent2
check "agent enabled" systemctl is-enabled zabbix-agent2
check "Server set" conf_is "Server=$S1"
check "ServerActive set" conf_is "ServerActive=$S1"
check "Hostname defaults to SF_HOSTNAME" conf_is "Hostname=forge-test"
check "no TLS with PSK off" bash -c "! grep -q '^TLS' $CONF"
check "10050 from the server" bash -c "ufw show added | grep -qxF '$(rule $S1)'"
check "one 10050 rule" test "$(rules_10050)" = 1
check "rule recorded" grep -qxF "ufw-rule from $S1 to any port 10050 proto tcp" /var/lib/server-forge/state
check "answers saved" grep -qx "SF_ZABBIX_SERVER=\"$S1\"" /etc/server-forge/answers.env

echo "zabbix: idempotence"
md5sum "$CONF" "$SRC" "$KEY" > /var/tmp/sums1; cp /var/lib/server-forge/state /var/tmp/state1
check "second run exits 0" inst "ufw zabbix-agent" "SF_ZABBIX_SERVER=$S1"
check "files unchanged" md5sum -c --quiet /var/tmp/sums1
check "state unchanged" diff -q /var/lib/server-forge/state /var/tmp/state1
check "still one 10050 rule" test "$(rules_10050)" = 1

echo "zabbix: server address changes"
check "install with another server exits 0" inst "ufw zabbix-agent" "SF_ZABBIX_SERVER=$S2"
check "new address allowed" bash -c "ufw show added | grep -qxF '$(rule $S2)'"
check "only one 10050 rule" test "$(rules_10050)" = 1
check_not "old rule left the state" grep -qF "ufw-rule from $S1 " /var/lib/server-forge/state
check "Server follows" conf_is "Server=$S2"
S6=2001:db8::10
check "IPv6 server exits 0" inst "ufw zabbix-agent" "SF_ZABBIX_SERVER=$S6"
check "IPv6 address allowed" bash -c "ufw show added | grep -qxF '$(rule $S6)'"
check "only the IPv6 rule" test "$(rules_10050)" = 1
check "Server is the IPv6 address" conf_is "Server=$S6"
check "agent active with IPv6 server" systemctl is-active zabbix-agent2
check "back to IPv4 exits 0" inst "ufw zabbix-agent" "SF_ZABBIX_SERVER=$S2"
check "only the IPv4 rule again" test "$(rules_10050)" = 1

echo "zabbix: PSK on"
out1=$(inst "ufw zabbix-agent" "SF_ZABBIX_SERVER=$S2" "SF_ZABBIX_PSK=yes" 2>&1)
psk=$(sed -n 's/^ZABBIX_PSK=//p' /etc/server-forge/secrets)
check "key is 64 hex chars" bash -c "[[ '$psk' =~ ^[0-9a-f]{64}$ ]]"
grep -qF "$psk" <<<"$out1" && pass "first run prints the key" || fail "first run prints the key"
grep -qF "PSK-forge-test" <<<"$out1" && pass "first run prints the identity" || fail "first run prints the identity"
out2=$(inst "ufw zabbix-agent" "SF_ZABBIX_SERVER=$S2" "SF_ZABBIX_PSK=yes" 2>&1)
grep -qF "$psk" <<<"$out2" && fail "second run does not print the key" || pass "second run does not print the key"
check "key unchanged" test "$(sed -n 's/^ZABBIX_PSK=//p' /etc/server-forge/secrets)" = "$psk"
check "PSK file holds the key" test "$(cat $PSKF)" = "$psk"
check_not "key not in the log" grep -qF "$psk" /var/log/server-forge.log
check_not "key not in the answers" grep -qF "$psk" /etc/server-forge/answers.env
check "TLSConnect=psk" conf_is "TLSConnect=psk"
check "TLSAccept=psk" conf_is "TLSAccept=psk"
check "identity" conf_is "TLSPSKIdentity=PSK-forge-test"
check "agent active with PSK" systemctl is-active zabbix-agent2

echo "zabbix: PSK turned off"
check "install with PSK off exits 0" inst "ufw zabbix-agent" "SF_ZABBIX_SERVER=$S2" "SF_ZABBIX_PSK=no"
check "no TLS keys left" bash -c "! grep -q '^TLS' $CONF"
check "agent active without PSK" systemctl is-active zabbix-agent2

echo "zabbix: upgrade to 8.0"
check "install 8.0 with PSK exits 0" inst "ufw zabbix-agent" "SF_ZABBIX_SERVER=$S2" "SF_ZABBIX_VERSION=8.0" "SF_ZABBIX_PSK=yes"
check "agent 8.0" version_is 8.0
check "8.0 from repo.zabbix.com" from_zabbix
check "agent active on 8.0" systemctl is-active zabbix-agent2
check "Server kept on 8.0" conf_is "Server=$S2"
check "PSK file before uninstall" test -s "$PSKF"

echo "zabbix: no downgrade"
check_out "downgrade says to uninstall first" 'server-forge uninstall zabbix-agent' inst "ufw zabbix-agent" "SF_ZABBIX_SERVER=$S2" "SF_ZABBIX_VERSION=7.0"
check_not "downgrade exits non-zero" inst "ufw zabbix-agent" "SF_ZABBIX_SERVER=$S2" "SF_ZABBIX_VERSION=7.0"
check "8.0 still installed" version_is 8.0

echo "zabbix: doctor"
check "doctor passes" "$SF" doctor
systemctl stop zabbix-agent2
check_out "doctor flags agent stopped" 'FAIL.*agent active' "$SF" doctor
systemctl start zabbix-agent2
ufw delete allow from "$S2" to any port 10050 proto tcp >/dev/null
check_out "doctor flags the 10050 rule missing" 'FAIL.*10050' "$SF" doctor
ufw allow from "$S2" to any port 10050 proto tcp >/dev/null

echo "zabbix: uninstall"
check "uninstall exits 0" "$SF" uninstall zabbix-agent
check_not "package removed" installed zabbix-agent2
check "nothing allows 10050" test "$(rules_10050)" = 0
check_not "rule left the state" grep -qF ' 10050 ' /var/lib/server-forge/state
check_not "source removed" test -e "$SRC"
check_not "key removed" test -e "$KEY"
check_not "PSK file removed" test -e "$PSKF"
check_not "PSK removed from the secrets" grep -q '^ZABBIX_PSK=' /etc/server-forge/secrets
check_not "component left the state" grep -qx 'component zabbix-agent' /var/lib/server-forge/state
done_tests
