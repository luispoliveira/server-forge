#!/usr/bin/env bash
# nginx: distro nginx + certbot, hardened defaults, unknown hosts closed, UFW 80/443, CrowdSec, doctor, uninstall.
# shellcheck source=helpers.sh
. /src/tests/helpers.sh
make_answers

CONF=/etc/nginx/conf.d/server-forge.conf
HEADERS=/etc/nginx/snippets/server-forge-headers.conf
SITE=/etc/nginx/sites-enabled/sf-test
NGX_ACQ=/etc/crowdsec/acquis.d/server-forge-nginx.yaml
# added RULE: how many times UFW has "ufw allow RULE"
added() { ufw show added | grep -cxF "ufw allow $1"; }
# nginx_log_sources: CrowdSec acquisition files that read nginx's logs
# access_reads: lines CrowdSec has read from nginx's access log (0 before the first)
access_reads() { cscli metrics show acquisition -o json | grep -A3 '"file:/var/log/nginx/access.log"' | sed -n 's/.*"reads": *\([0-9]*\).*/\1/p' | head -1 | grep . || echo 0; }
# reads_after_3: 3 requests make CrowdSec read exactly 3 lines (twice-read logs would make 6)
reads_after_3() {
  local before i n
  before=$(access_reads)
  for i in 1 2 3; do curl -s -o /dev/null http://127.0.0.1/; done
  for i in $(seq 20); do n=$(access_reads); [ $((n - before)) -ge 3 ] && break; sleep 1; done
  sleep 2; n=$(access_reads)
  [ $((n - before)) = 3 ] || { echo "read $((n - before)) lines for 3 requests"; return 1; }
}
nginx_log_sources() { grep -ls '/var/log/nginx' /etc/crowdsec/acquis.yaml /etc/crowdsec/acquis.d/* 2>/dev/null | wc -l; }

echo "nginx: install without CrowdSec"
check "install exits 0" inst "ufw nginx"
check "nginx installed" installed nginx
check "certbot installed" installed certbot
check "certbot nginx plugin installed" installed python3-certbot-nginx
check "nginx -t" nginx -t
check "nginx enabled" systemctl is-enabled nginx
check "nginx active" systemctl is-active nginx
check_not "no certificate requested" test -d /etc/letsencrypt/live
check_not "crowdsec not installed" installed crowdsec
check_not "no acquisition file" test -e "$NGX_ACQ"

echo "nginx: hardened defaults"
check "server_tokens off" bash -c "nginx -T 2>/dev/null | grep -Eq '^\s*server_tokens off;'"
check_not "no other server_tokens" bash -c "nginx -T 2>/dev/null | grep -E '^\s*server_tokens ' | grep -vq 'server_tokens off;'"
check "TLSv1.2 and TLSv1.3 only" bash -c "nginx -T 2>/dev/null | grep -E '^\s*ssl_protocols ' | grep -vq 'ssl_protocols TLSv1.2 TLSv1.3;' && exit 1; nginx -T 2>/dev/null | grep -Eq '^\s*ssl_protocols TLSv1.2 TLSv1.3;'"
check "rate zone general 10r/s" grep -q 'zone=general:10m rate=10r/s' "$CONF"
check "rate zone api 30r/s" grep -q 'zone=api:10m rate=30r/s' "$CONF"
for h in X-Frame-Options X-Content-Type-Options Referrer-Policy Strict-Transport-Security Permissions-Policy; do
  check "headers snippet has $h" grep -q "add_header $h " "$HEADERS"
done
# Unknown host: curl exit 52 = empty reply (444 closes the connection).
check "unknown host gets no response" bash -c 'curl -s -o /dev/null -H "Host: nobody.example" http://127.0.0.1/; [ $? = 52 ]'
cat > "$SITE" <<'NGX'
server {
    listen 80;
    server_name sf-test.example;
    include snippets/server-forge-headers.conf;
    location / { return 200 "ok\n"; }
}
NGX
systemctl reload nginx; sleep 1 # reload returns before the workers serve the new site
hdr=$(curl -sI -H 'Host: sf-test.example' http://127.0.0.1/)
grep -qi '^Server: nginx\s*$' <<<"$hdr" && pass "Server header has no version" || fail "Server header has no version"
grep -qi '^X-Frame-Options: SAMEORIGIN' <<<"$hdr" && pass "site including the snippet sends the headers" || fail "site including the snippet sends the headers"

echo "nginx: firewall"
check "80/tcp allowed once" test "$(added 80/tcp)" = 1
check "443/tcp allowed once" test "$(added 443/tcp)" = 1
check "80/tcp recorded" grep -qx 'ufw-rule 80/tcp' /var/lib/server-forge/state
check "443/tcp recorded" grep -qx 'ufw-rule 443/tcp' /var/lib/server-forge/state

echo "nginx: with CrowdSec (added after nginx)"
check "install with crowdsec exits 0" inst "ufw crowdsec nginx"
check "nginx collection enabled" bash -c 'cscli collections list -o raw | grep -q "^crowdsecurity/nginx,enabled"'
check "nginx logs acquired exactly once" test "$(nginx_log_sources)" = 1
check "CrowdSec reads each access log line once" reads_after_3

echo "nginx: idempotence"
md5sum /etc/nginx/nginx.conf "$CONF" "$HEADERS" /etc/nginx/sites-enabled/* /etc/crowdsec/acquis.yaml /etc/crowdsec/acquis.d/* > /var/tmp/sums1 2>/dev/null
cp /var/lib/server-forge/state /var/tmp/state1
check "second run exits 0" inst "ufw crowdsec nginx"
check "files unchanged" md5sum -c --quiet /var/tmp/sums1
check "state unchanged" diff -q /var/lib/server-forge/state /var/tmp/state1
check "80/tcp still once" test "$(added 80/tcp)" = 1
check "nginx logs still acquired once" test "$(nginx_log_sources)" = 1

echo "nginx: doctor"
check "doctor passes" "$SF" doctor
systemctl stop nginx
check_out "doctor flags nginx stopped" 'FAIL.*nginx active' "$SF" doctor
systemctl start nginx
ufw delete allow 443/tcp >/dev/null
check_out "doctor flags 443/tcp missing" 'FAIL.*firewall allows 443/tcp' "$SF" doctor
ufw allow 443/tcp >/dev/null

echo "nginx: uninstall"
mkdir -p /etc/letsencrypt/keep && touch /etc/letsencrypt/keep/cert
check "uninstall exits 0" "$SF" uninstall nginx
check_not "nginx removed" installed nginx
check "80/tcp closed" test "$(added 80/tcp)" = 0
check "443/tcp closed" test "$(added 443/tcp)" = 0
check_not "80/tcp left the state" grep -qx 'ufw-rule 80/tcp' /var/lib/server-forge/state
check "user site kept" test -f "$SITE"
check "letsencrypt kept" test -f /etc/letsencrypt/keep/cert
check_not "server-forge conf removed" test -e "$CONF"
check_not "headers snippet removed" test -e "$HEADERS"
check_not "acquisition file removed" test -e "$NGX_ACQ"
check_not "component left the state" grep -qx 'component nginx' /var/lib/server-forge/state

echo "nginx: uninstall keeps ports listed in SF_UFW_ALLOW"
check "reinstall with 80/tcp in SF_UFW_ALLOW" inst "ufw nginx" 'SF_UFW_ALLOW="80/tcp"'
check "uninstall exits 0" "$SF" uninstall nginx
check "80/tcp kept" test "$(added 80/tcp)" = 1
check "443/tcp closed" test "$(added 443/tcp)" = 0
done_tests
