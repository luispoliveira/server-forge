#!/usr/bin/env bash
# The minimal protection components: unattended-upgrades, crowdsec and audit, each installed on its own.
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
make_answers

# inst COMPONENTS [KEY=value...]: headless install of only COMPONENTS, extra answers last so they win.
inst() {
  local c=$1; shift
  { cat /root/answers.env; echo "SF_COMPONENTS=\"$c\""; printf '%s\n' "$@"; } > /var/tmp/p.env
  "$SF" install --yes --config /var/tmp/p.env
}
installed() { [ "$(dpkg-query -W -f '${db:Status-Status}' "$1" 2>/dev/null)" = installed ]; }
apt_value() { apt-config dump "$1" | sed -n "s/^$1 \"\(.*\)\";\$/\1/p"; }

echo "unattended-upgrades: validation"
DROPIN=/etc/apt/apt.conf.d/52server-forge-upgrades
check_not "bad reboot answer refused" inst unattended-upgrades SF_UPGRADES_REBOOT=maybe
check_not "bad reboot time refused" inst unattended-upgrades SF_UPGRADES_REBOOT_TIME=25:00
check_not "nothing written after refused runs" test -e "$DROPIN"

echo "unattended-upgrades: install"
check "install exits 0" inst unattended-upgrades
check "package installed" installed unattended-upgrades
check "daily upgrade on" test "$(apt_value APT::Periodic::Unattended-Upgrade)" = 1
check "daily update on" test "$(apt_value APT::Periodic::Update-Package-Lists)" = 1
check "reboot on by default" test "$(apt_value Unattended-Upgrade::Automatic-Reboot)" = true
check "reboot at 04:00 by default" test "$(apt_value Unattended-Upgrade::Automatic-Reboot-Time)" = 04:00
check "three security origins" test "$(apt-config dump Unattended-Upgrade::Allowed-Origins | grep -c '::Allowed-Origins:: ".*-security";$')" = 3
check "no other origin" test "$(apt-config dump Unattended-Upgrade::Allowed-Origins | grep -c '::Allowed-Origins:: ')" = 3
check "no mail" test -z "$(apt_value Unattended-Upgrade::Mail)"
check "dry run works" unattended-upgrade --dry-run

cp "$DROPIN" /var/tmp/dropin1
check "second run exits 0" inst unattended-upgrades
check "drop-in unchanged" diff -q "$DROPIN" /var/tmp/dropin1

check "reboot off applies" inst unattended-upgrades SF_UPGRADES_REBOOT=no
check "reboot off" test "$(apt_value Unattended-Upgrade::Automatic-Reboot)" = false

echo "unattended-upgrades: doctor"
check "doctor passes" "$SF" doctor
echo '*** System restart required ***' > /var/run/reboot-required
check_out "doctor warns about reboot" 'WARN.*reboot required' "$SF" doctor
check "a warning does not fail doctor" "$SF" doctor
rm /var/run/reboot-required
mv "$DROPIN" /var/tmp/dropin.gone
check_out "doctor flags missing drop-in" 'FAIL.*[Uu]nattended' "$SF" doctor
check_not "doctor exits non-zero" "$SF" doctor
mv /var/tmp/dropin.gone "$DROPIN"

echo "unattended-upgrades: uninstall"
mv "$DROPIN" /var/tmp/dropin.keep; mkdir "$DROPIN" # rm -f fails on a directory
check_out "failed uninstall is reported" 'FAIL.*unattended-upgrades' "$SF" uninstall unattended-upgrades
check_not "failed uninstall exits non-zero" "$SF" uninstall unattended-upgrades
check "failed uninstall keeps the component" grep -qx 'component unattended-upgrades' /var/lib/server-forge/state
rmdir "$DROPIN"; mv /var/tmp/dropin.keep "$DROPIN"
check "uninstall exits 0" "$SF" uninstall unattended-upgrades
check_not "drop-in removed" test -e "$DROPIN"
check "package kept" installed unattended-upgrades

echo "crowdsec: validation"
for bad in "203.0.113.7 office" "010.0.0.1" "1.2.3.256" "10.0.0.0/33" "2001:db8::/129" "1:2:3:4:5:6:7:8:9" "a::b::c"; do
  check_not "allowlist refused: $bad" inst crowdsec "SF_CROWDSEC_ALLOWLIST=\"$bad\""
done
check_not "nothing installed after refused runs" installed crowdsec
valid() { bash -c '. /src/lib/common.sh; valid_ip_or_cidr "$1"' _ "$1"; }
for good in 203.0.113.7 0.0.0.0/0 203.0.113.0/24 2001:db8::1 2001:DB8::/32 ::1 :: fe80::/10 1:2:3:4:5:6:7:8; do
  check "address accepted: $good" valid "$good"
done

echo "crowdsec: key mismatch"
apply_bad_key() { CROWDSEC_KEY_SHA256=0000 bash -c 'set -euo pipefail; . /src/lib/common.sh; . /src/components/crowdsec.sh; SF_CROWDSEC_ALLOWLIST= apply_crowdsec'; }
check_out "mismatch names the key" 'gpgkey|key' apply_bad_key
check_not "mismatch fails" apply_bad_key
check_not "no source left" bash -c 'grep -rqs packagecloud.io/crowdsec /etc/apt/sources.list.d'
check_not "no package installed" installed crowdsec

echo "crowdsec: install"
SRC=/etc/apt/sources.list.d/crowdsec.sources
ALLOW="203.0.113.0/24 198.51.100.9 2001:db8::1"
check "install exits 0" inst "ufw crowdsec" "SF_CROWDSEC_ALLOWLIST=\"$ALLOW\""
check "engine and nftables bouncer installed" bash -c "$(declare -f installed); installed crowdsec && installed crowdsec-firewall-bouncer-nftables"
check "crowdsec comes from packagecloud" bash -c 'apt-cache policy crowdsec | grep -A2 "^ \*\*\*" | grep -q packagecloud.io/crowdsec'
check "exactly one crowdsec source" test "$(grep -rl packagecloud.io/crowdsec /etc/apt/sources.list.d | wc -l)" = 1
check "linux collection" bash -c 'cscli collections list -o raw | grep -q "^crowdsecurity/linux,enabled"'
check "sshd collection" bash -c 'cscli collections list -o raw | grep -q "^crowdsecurity/sshd,enabled"'
check "engine active" systemctl is-active crowdsec
check "bouncer active" systemctl is-active crowdsec-firewall-bouncer
listed() { cscli allowlists inspect server-forge -o raw | awk -F, '$1 == "server-forge" { print $3 }'; }
for e in $ALLOW; do check "allowlisted: $e" grep -qxF "$e" <<<"$(listed)"; done
check_out "address inside the range is allowlisted" '203.0.113.7 is allowlisted' cscli allowlists check 203.0.113.7
check_out "not enrolled in the console" 'Enrolled.*not enrolled' cscli console status
check_not "no enrollment answer or secret" grep -rqi enroll /etc/server-forge

echo "crowdsec: idempotence and sync"
listed > /var/tmp/al1; md5sum "$SRC" /etc/apt/preferences.d/crowdsec /etc/apt/keyrings/crowdsec.asc > /var/tmp/sums1
check "second run exits 0" inst "ufw crowdsec" "SF_CROWDSEC_ALLOWLIST=\"$ALLOW\""
check "apt files unchanged" md5sum -c --quiet /var/tmp/sums1
check "allowlist unchanged" diff -q <(listed) /var/tmp/al1
check "still one source" test "$(grep -rl packagecloud.io/crowdsec /etc/apt/sources.list.d | wc -l)" = 1
cscli allowlists create other -d other >/dev/null 2>&1; cscli allowlists add other 192.0.2.1 >/dev/null 2>&1
check "shorter list applies" inst "ufw crowdsec" 'SF_CROWDSEC_ALLOWLIST="203.0.113.0/24"'
check "removed entry gone" test "$(listed)" = 203.0.113.0/24
check "other allowlist left alone" bash -c 'cscli allowlists inspect other -o raw | grep -q 192.0.2.1'

echo "crowdsec: doctor"
check "doctor passes" "$SF" doctor
systemctl stop crowdsec-firewall-bouncer
check_out "doctor flags the bouncer" 'FAIL.*bouncer' "$SF" doctor
check_not "doctor exits non-zero" "$SF" doctor
systemctl start crowdsec-firewall-bouncer

echo "crowdsec: uninstall"
ufw status > /var/tmp/ufw1
check "uninstall exits 0" "$SF" uninstall crowdsec
check_not "engine purged" installed crowdsec
check_not "bouncer purged" installed crowdsec-firewall-bouncer-nftables
check_not "source gone" test -e "$SRC"
check_not "key gone" test -e /etc/apt/keyrings/crowdsec.asc
check_not "nft tables gone" bash -c 'nft list tables | grep -q crowdsec'
check "ufw unchanged" diff -q <(ufw status) /var/tmp/ufw1

echo "audit: install"
RULES=/etc/audit/rules.d/50-server-forge.rules
REPORT=/var/log/lynis-report.dat
check "install exits 0" inst audit
check "auditd installed" installed auditd
check "lynis installed" installed lynis
check "auditd enabled" systemctl is-enabled auditd
check "rules file identical to the repo" cmp "$RULES" /src/components/audit.rules
check "every rule has an sf- key" bash -c "! grep -E '^-[wa]' '$RULES' | grep -qv -- '-k sf-'"
for p in /etc/passwd /etc/group /etc/shadow /etc/gshadow /etc/sudoers /etc/sudoers.d/ /etc/ssh/sshd_config /etc/ssh/sshd_config.d/ /etc/server-forge/ /var/log/wtmp /var/log/btmp /var/log/lastlog; do
  check "watches $p" grep -qF -- "-w $p -p wa" "$RULES"
done
check "watches time changes" grep -qE -- '-S .*(adjtimex|settimeofday|clock_settime)' "$RULES"
check_not "rules not immutable" grep -q -- '^-e 2' "$RULES"
check "report has a hardening index" grep -qE '^hardening_index=([0-9]|[1-9][0-9]|100)$' "$REPORT"
check "lynis timer enabled" systemctl is-enabled server-forge-lynis.timer
check "lynis timer has a next run" bash -c 'systemctl list-timers --all | grep -q server-forge-lynis.timer'
check "timer is monthly and persistent" bash -c 'u=/etc/systemd/system/server-forge-lynis.timer; grep -q "^OnCalendar=monthly" $u && grep -q "^Persistent=true" $u'
check_not "distro daily lynis timer disabled" systemctl is-enabled lynis.timer

echo "audit: idempotence"
md5sum "$RULES" /etc/systemd/system/server-forge-lynis.* > /var/tmp/sums2
check "second run exits 0" inst audit
check "rules and units unchanged" md5sum -c --quiet /var/tmp/sums2

echo "audit: doctor"
check "doctor passes" "$SF" doctor
check_out "doctor skips auditd in a container" 'SKIP.*auditd' "$SF" doctor
check_out "doctor shows the hardening index" 'INFO.*hardening index [0-9]+.*0 days' "$SF" doctor
touch -d '41 days ago' "$REPORT"
check_out "doctor warns about a stale report" 'WARN.*lynis report' "$SF" doctor
check "a stale report does not fail doctor" "$SF" doctor
mv "$REPORT" /var/tmp/report
check_out "doctor warns about a missing report" 'WARN.*lynis report' "$SF" doctor
mv /var/tmp/report "$REPORT"
systemctl disable --now server-forge-lynis.timer >/dev/null 2>&1
check_out "doctor flags the lynis timer" 'FAIL.*lynis timer' "$SF" doctor
check_not "doctor exits non-zero" "$SF" doctor
systemctl enable --now server-forge-lynis.timer >/dev/null 2>&1

echo "audit: rule loading (stubbed kernel)"
# load AUDITCTL_OUTPUT: audit_load_rules with augenrules failing, as when the kernel refuses the last rule.
load() {
  LOADED=$1 bash -c 'set -euo pipefail; SF_ROOT=/src; . /src/lib/common.sh; . /src/components/audit.sh
    augenrules() { return 1; }; auditctl() { printf "%s\n" "$LOADED"; }; audit_load_rules'
}
all_keys=$(grep -o 'sf-[a-z-]*$' /src/components/audit.rules | sort -u)
check "a refused rule is tolerated when every sf- key loaded" load "$all_keys"
check_not "a missing sf- key fails the apply" load "$(grep -v sf-sshd <<<"$all_keys")"
check_not "no rules loaded fails the apply" load "No rules"

echo "audit: uninstall"
check "uninstall exits 0" "$SF" uninstall audit
check_not "auditd removed" installed auditd
check_not "lynis removed" installed lynis
check_not "rules gone" test -e "$RULES"
check_not "timer gone" test -e /etc/systemd/system/server-forge-lynis.timer
check "report kept" test -f "$REPORT"
done_tests
