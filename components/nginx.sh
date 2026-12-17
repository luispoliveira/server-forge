# shellcheck shell=bash
DESCRIPTION="nginx and certbot (distro), hardened defaults, UFW 80/443"
PROFILES="web docker-host"
KEYS=""

NGINX_PACKAGES="nginx nginx-common certbot python3-certbot-nginx"
NGINX_MAIN=/etc/nginx/nginx.conf
NGINX_CONF=/etc/nginx/conf.d/server-forge.conf
NGINX_HEADERS=/etc/nginx/snippets/server-forge-headers.conf
NGINX_DEFAULT=/etc/nginx/sites-available/server-forge-default
NGINX_DEFAULT_LINK=/etc/nginx/sites-enabled/server-forge-default
NGINX_ACQUIS=/etc/crowdsec/acquis.d/server-forge-nginx.yaml
NGINX_PORTS="80/tcp 443/tcp"

validate_nginx() { :; }

plan_nginx() {
  echo "install $NGINX_PACKAGES (no certificate is requested)"
  echo "server_tokens off, TLSv1.2/TLSv1.3 only, rate-limit zones general (10r/s) and api (30r/s)"
  echo "security headers in $NGINX_HEADERS (include it in each site; HSTS covers subdomains)"
  echo "default site: requests for unknown hosts are closed (444)"
  if command -v ufw >/dev/null || [[ ${SELECTED:-} == *" ufw "* ]]; then echo "UFW: allow $NGINX_PORTS"; fi
  if command -v cscli >/dev/null || [[ ${SELECTED:-} == *" crowdsec "* ]]; then
    echo "CrowdSec: collection crowdsecurity/nginx, read nginx's logs"
  fi
}

nginx_headers() {
  cat <<'NGX'
# server-forge: include in each server block (add_header at http level is dropped by any add_header below it).
add_header X-Frame-Options "SAMEORIGIN" always;
add_header X-Content-Type-Options "nosniff" always;
add_header Referrer-Policy "strict-origin-when-cross-origin" always;
add_header Strict-Transport-Security "max-age=63072000; includeSubDomains; preload" always;
add_header Permissions-Policy "geolocation=(), microphone=(), camera=()" always;
NGX
}

# CrowdSec: the nginx collection, and nginx's logs in its acquisition exactly once (CrowdSec installed after nginx
# may already read them through a file of its own: then ours goes).
nginx_crowdsec() {
  local had=
  [ -f "$NGINX_ACQUIS" ] && had=$(cat "$NGINX_ACQUIS")
  if cscli collections list -o raw | grep -q '^crowdsecurity/nginx,enabled'; then :; else
    cscli hub update
    cscli collections install crowdsecurity/nginx
    had=changed
  fi
  if { grep -ls '/var/log/nginx' /etc/crowdsec/acquis.yaml /etc/crowdsec/acquis.d/* 2>/dev/null || true; } | grep -vqxF "$NGINX_ACQUIS"; then
    rm -f "$NGINX_ACQUIS"
  else
    install -d -m 755 "${NGINX_ACQUIS%/*}"
    printf 'filenames:\n  - /var/log/nginx/*.log\nlabels:\n  type: nginx\n' | put_file "$NGINX_ACQUIS"
  fi
  [ "$had" = "$(cat "$NGINX_ACQUIS" 2>/dev/null)" ] || systemctl reload crowdsec 2>/dev/null || systemctl restart crowdsec
}

apply_nginx() {
  local r before
  # The snippet first: a site that includes it must not stop nginx from starting when the package is reinstalled.
  install -d -m 755 "${NGINX_HEADERS%/*}"
  nginx_headers | put_file "$NGINX_HEADERS"
  # shellcheck disable=SC2086
  if [ "$({ dpkg-query -W -f '${db:Status-Status}\n' $NGINX_PACKAGES 2>/dev/null || true; } | grep -cx installed)" != 4 ]; then
    apt_get install $NGINX_PACKAGES
  fi
  before=$(cat "$NGINX_MAIN" "$NGINX_CONF" "$NGINX_DEFAULT" 2>/dev/null; ls /etc/nginx/sites-enabled)
  # nginx.conf sets them (26.04: server_tokens build; 24.04: TLSv1 TLSv1.1): set again in conf.d is "duplicate".
  sed -E 's/^([[:space:]]*)(server_tokens|ssl_protocols)([[:space:]])/\1# server-forge: \2\3/' "$NGINX_MAIN" | put_file "$NGINX_MAIN"
  put_file "$NGINX_CONF" <<'NGX'
# server-forge
server_tokens off;
ssl_protocols TLSv1.2 TLSv1.3;
limit_req_zone $binary_remote_addr zone=general:10m rate=10r/s;
limit_req_zone $binary_remote_addr zone=api:10m rate=30r/s;
NGX
  put_file "$NGINX_DEFAULT" <<'NGX'
# server-forge: requests for hosts no site serves are closed without a response.
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    return 444;
}
NGX
  rm -f /etc/nginx/sites-enabled/default
  ln -sfn "$NGINX_DEFAULT" "$NGINX_DEFAULT_LINK"
  nginx -t
  systemctl enable --now nginx
  [ "$before" = "$(cat "$NGINX_MAIN" "$NGINX_CONF" "$NGINX_DEFAULT"; ls /etc/nginx/sites-enabled)" ] || systemctl reload nginx
  if command -v ufw >/dev/null; then
    for r in $NGINX_PORTS; do
      ufw show added | grep -qxF "ufw allow $r" && continue
      ufw allow "$r"
      state_add "ufw-rule $r"
    done
  fi
  if command -v cscli >/dev/null; then nginx_crowdsec; fi
}

doctor_nginx() {
  local r
  doctor_check "nginx active" systemctl is-active nginx
  doctor_check "nginx configuration valid" nginx -t
  if command -v ufw >/dev/null; then
    for r in $NGINX_PORTS; do doctor_check "firewall allows $r" bash -c "ufw show added | grep -qxF 'ufw allow $r'"; done
  fi
}

# Remove, not purge: sites in /etc/nginx and certificates in /etc/letsencrypt stay.
uninstall_nginx() {
  local r
  # shellcheck disable=SC2086
  apt_get remove $NGINX_PACKAGES
  [ -f "$NGINX_MAIN" ] && sed -E 's/^([[:space:]]*)# server-forge: /\1/' "$NGINX_MAIN" | put_file "$NGINX_MAIN"
  rm -f "$NGINX_CONF" "$NGINX_HEADERS" "$NGINX_DEFAULT" "$NGINX_DEFAULT_LINK"
  if [ -f "$NGINX_ACQUIS" ]; then
    rm -f "$NGINX_ACQUIS"
    systemctl reload crowdsec 2>/dev/null || true
  fi
  for r in $NGINX_PORTS; do
    state_has "ufw-rule $r" || continue
    [[ " ${SF_UFW_ALLOW:-} " == *" $r "* ]] && continue
    ufw delete allow "$r"
    state_del "ufw-rule $r"
  done
}
