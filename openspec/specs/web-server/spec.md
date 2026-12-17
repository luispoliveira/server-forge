# web-server Specification

## Purpose

Install nginx and certbot from the distro with hardened defaults and an empty default site, open the web
ports in the firewall, let CrowdSec read nginx's logs when it is installed, and let `doctor` check it.

## Requirements

### Requirement: nginx and certbot
`nginx` (profiles `web`, `docker-host`) SHALL install the distro's `nginx`, `certbot` and `python3-certbot-nginx`,
enable nginx, and SHALL NOT request any certificate.

#### Scenario: Fresh server
- **WHEN** `nginx` is applied on 24.04 or 26.04
- **THEN** `nginx -t` succeeds and the service is enabled and active

### Requirement: Hardened defaults
`nginx` SHALL turn `server_tokens` off, allow only TLSv1.2 and TLSv1.3, define the rate-limit zones `general` (10r/s)
and `api` (30r/s), provide a security-headers snippet (`X-Frame-Options`, `X-Content-Type-Options`,
`Referrer-Policy`, `Strict-Transport-Security`, `Permissions-Policy`), and replace the default site with one that
closes requests for unknown hosts.

#### Scenario: Unknown host
- **WHEN** a request reaches port 80 with no matching site
- **THEN** the connection is closed without a response

#### Scenario: Second run
- **WHEN** `install` runs again
- **THEN** no file content changes

### Requirement: Firewall ports
`nginx` SHALL allow 80/tcp and 443/tcp in UFW, recording the rules it added.

#### Scenario: Ports open
- **WHEN** `nginx` is applied with UFW active
- **THEN** 80/tcp and 443/tcp are allowed once each

### Requirement: CrowdSec protection for nginx
When CrowdSec is installed, `nginx` SHALL install `crowdsecurity/nginx` and make CrowdSec read nginx's logs.

#### Scenario: With CrowdSec
- **WHEN** `crowdsec` and `nginx` are applied
- **THEN** the collection is enabled and nginx's logs are in CrowdSec's acquisition exactly once

#### Scenario: Without CrowdSec
- **WHEN** only `nginx` is applied
- **THEN** it succeeds and installs nothing of CrowdSec

### Requirement: nginx doctor and uninstall
`doctor` SHALL check that nginx is active, its configuration is valid and UFW allows 80/tcp and 443/tcp.
`uninstall nginx` SHALL remove the packages and server-forge's files and delete the recorded rules not listed in
`SF_UFW_ALLOW`, keeping site files and `/etc/letsencrypt`.

#### Scenario: Uninstall
- **WHEN** `uninstall nginx` runs
- **THEN** ports 80 and 443 are closed and a site file the user added is still there
