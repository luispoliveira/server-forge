#!/usr/bin/env bash
# CLI engine: usage, system checks, answers parser, selection, plan, commands without state.
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
make_answers

echo "usage"
check_out "help exits 0 and shows usage" 'Usage: server-forge' "$SF" help
check_not "unknown subcommand fails" "$SF" frobnicate
check_out "unknown subcommand prints usage" 'Usage: server-forge' "$SF" frobnicate
check_not "extra argument fails" "$SF" list extra
check_not "unknown option fails" "$SF" plan --frob

echo "supported systems"
printf 'ID=ubuntu\nVERSION_ID="22.04"\n' > /var/tmp/os-2204
check_out "ubuntu 22.04 refused" '24\.04 .*26\.04|26\.04 .*24\.04' env SF_OS_RELEASE=/var/tmp/os-2204 "$SF" plan --yes --config /root/answers.env
printf 'ID=debian\nVERSION_ID="13"\n' > /var/tmp/os-deb
check_not "debian refused" env SF_OS_RELEASE=/var/tmp/os-deb "$SF" plan --yes --config /root/answers.env
id bob >/dev/null 2>&1 || useradd -m bob
cp /root/answers.env /var/tmp/answers.env && chmod 644 /var/tmp/answers.env
check_out "non-root refused" 'root' su bob -c "$SF install --yes --config /var/tmp/answers.env"
check "list works without root" su bob -c "$SF list"

echo "answers parser"
cat > /var/tmp/evil.env <<'ANS'
SF_PROFILE=minimal
SF_HOSTNAME=$(touch /var/tmp/pwned)
SF_ADMIN_USER=alice
SF_ADMIN_PUBKEY='x'
ANS
"$SF" plan --yes --config /var/tmp/evil.env >/dev/null 2>&1
check_not "command substitution not run" test -e /var/tmp/pwned
printf 'SF_PROFILE=minimal\nthis is not a pair\n' > /var/tmp/bad.env
check_out "malformed line named" 'line 2' "$SF" plan --yes --config /var/tmp/bad.env
printf 'SF_PROFILE=minimal\nSF_ADMIN_PASSWORD=x\n' > /var/tmp/pw.env
check_out "password key refused" 'line 2' "$SF" plan --yes --config /var/tmp/pw.env
check_not "password key exits non-zero" "$SF" plan --yes --config /var/tmp/pw.env
printf 'sf_lower=1\n' > /var/tmp/lower.env
check_not "lowercase key refused" "$SF" plan --yes --config /var/tmp/lower.env

echo "selection"
check_out "minimal selects every component in order" '^Components: base admin-user ufw ssh crowdsec unattended-upgrades audit$' "$SF" plan --yes --config /root/answers.env
{ cat /root/answers.env; echo 'SF_COMPONENTS="audit crowdsec ssh"'; } > /var/tmp/order2.env
check_out "protection runs after access" '^Components: ssh crowdsec audit$' "$SF" plan --yes --config /var/tmp/order2.env
{ cat /root/answers.env; echo 'SF_COMPONENTS="ssh base"'; } > /var/tmp/order.env
check_out "explicit components keep fixed order" '^Components: base ssh$' "$SF" plan --yes --config /var/tmp/order.env
{ cat /root/answers.env; echo 'SF_COMPONENTS="crowdsec tailscale ssh ufw"'; echo SF_TAILSCALE_AUTHKEY=tskey-auth-TEST; } > /var/tmp/order5.env
check_out "tailscale runs right after ssh" '^Components: ufw ssh tailscale crowdsec$' "$SF" plan --yes --config /var/tmp/order5.env
{ cat /root/answers.env; echo 'SF_PROFILE=docker-host'; } > /var/tmp/dh.env
check_out "docker-host adds docker, nginx and server-shell last" '^Components: base admin-user ufw ssh crowdsec unattended-upgrades audit docker nginx server-shell$' "$SF" plan --yes --config /var/tmp/dh.env
{ cat /root/answers.env; echo 'SF_PROFILE=web'; } > /var/tmp/web.env
check_out "web adds nginx, server-shell and node" '^Components: base admin-user ufw ssh crowdsec unattended-upgrades audit nginx server-shell node$' "$SF" plan --yes --config /var/tmp/web.env
{ cat /root/answers.env; echo 'SF_PROFILE=db'; } > /var/tmp/db.env
check_out "db adds postgresql, redis and server-shell" '^Components: base admin-user ufw ssh crowdsec unattended-upgrades audit postgresql redis server-shell$' "$SF" plan --yes --config /var/tmp/db.env
check_out "list shows postgresql in db" '^postgresql +not installed +db +PostgreSQL' "$SF" list
{ cat /root/answers.env; echo 'SF_COMPONENTS="server-shell zabbix-agent nginx docker admin-user"'; echo SF_ZABBIX_SERVER=192.0.2.10; } > /var/tmp/order3.env
check_out "zabbix-agent runs after nginx, before server-shell" '^Components: admin-user docker nginx zabbix-agent server-shell$' "$SF" plan --yes --config /var/tmp/order3.env
{ cat /root/answers.env; echo 'SF_COMPONENTS="backups postgresql"'; echo SF_BACKUP_HOST=192.0.2.20; echo SF_BACKUP_USER=u1; } > /var/tmp/order4.env
check_out "backups run last" '^Components: postgresql backups$' "$SF" plan --yes --config /var/tmp/order4.env
check_out "backups is in no profile" '^backups +not installed +restic' "$SF" list
check_out "node is in web" '^node +not installed +web +PM2' "$SF" list
check_out "zabbix-agent is in no profile" '^zabbix-agent +not installed +Zabbix' "$SF" list
check_out "skipped component shown in the plan" '^  server-shell: SKIP: ' "$SF" plan --yes --config /var/tmp/web.env
{ cat /root/answers.env; echo 'SF_PROFILE=gaming'; } > /var/tmp/prof.env
check_not "unknown profile refused" "$SF" plan --yes --config /var/tmp/prof.env
{ cat /root/answers.env; echo 'SF_COMPONENTS="base nope"'; } > /var/tmp/comp.env
check_not "unknown component refused" "$SF" plan --yes --config /var/tmp/comp.env
grep -v SF_ADMIN_USER /root/answers.env > /var/tmp/missing.env
check_out "missing required answer refused with --yes" 'SF_ADMIN_USER' "$SF" plan --yes --config /var/tmp/missing.env

echo "plan changes nothing"
check "plan exits 0" "$SF" plan --yes --config /root/answers.env
check_not "no state after plan" test -e /var/lib/server-forge/state
check_not "no ssh drop-in after plan" test -e /etc/ssh/sshd_config.d/00-server-forge.conf
check_not "no answers saved after plan" test -e /etc/server-forge/answers.env

echo "doctor WARN/INFO"
doctor_lines() { bash -c '. /src/lib/common.sh; . /src/lib/ui.sh; exec 3>&1; doctor_warn "w"; doctor_info "i"; doctor_check "p" true; exit "$DOCTOR_FAILS"'; }
check "WARN and INFO do not fail doctor" doctor_lines
check_out "WARN line printed" 'WARN.*w' doctor_lines
check_out "INFO line printed" 'INFO.*i' doctor_lines

echo "commands without state"
check_out "list shows not installed" '^base +not installed' "$SF" list
check_not "doctor fails without state" "$SF" doctor
check_out "doctor says no installation" 'no installation' "$SF" doctor
check_not "update fails without state" "$SF" update
check_not "uninstall fails without state" "$SF" uninstall
done_tests
