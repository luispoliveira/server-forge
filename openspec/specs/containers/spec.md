# containers Specification

## Purpose

Install Docker Engine and Compose from Docker's repository so that published ports stay on 127.0.0.1 unless the
user gives an address, without overwriting an existing Docker setup, and let `doctor` check it.

## Requirements

### Requirement: Docker from the official repository
`docker` (profile `docker-host`) SHALL install `docker-ce docker-ce-cli containerd.io docker-buildx-plugin
docker-compose-plugin` from Docker's apt repository for the server's release. It SHALL write the source file itself,
SHALL refuse a repository key that does not match the sha256 kept in server-forge, and SHALL NOT run a downloaded
install script.

#### Scenario: Fresh server
- **WHEN** `docker` is applied
- **THEN** `docker compose version` succeeds and the `docker` service is enabled and active

#### Scenario: Key mismatch
- **WHEN** the downloaded key does not match the pinned sha256
- **THEN** the run exits ≠ 0 and no apt source is written

### Requirement: Ports published on localhost by default
`docker` SHALL write `/etc/docker/daemon.json` so that a port published without a host address binds to 127.0.0.1 on
the default bridge and on user-defined networks, and SHALL use the `local` log driver.

#### Scenario: Compose network
- **WHEN** a container on a newly created user-defined network publishes `8080:80`
- **THEN** the port listens on 127.0.0.1 only

#### Scenario: Default bridge
- **WHEN** `docker run -p 8080:80` runs on the default network
- **THEN** the port listens on 127.0.0.1 only

### Requirement: Existing Docker setup is not overwritten
Before any change, the run SHALL exit ≠ 0 when `/etc/docker/daemon.json` exists with content different from what
`docker` writes, or when a distro package that conflicts with Docker's packages is installed, naming the file or the
packages.

#### Scenario: Foreign daemon.json
- **WHEN** `daemon.json` holds other settings
- **THEN** the run exits ≠ 0 and the file is unchanged

#### Scenario: docker.io installed
- **WHEN** the `docker.io` package is installed
- **THEN** the run exits ≠ 0, names `docker.io` and nothing is installed or removed

### Requirement: Admin in group docker
`docker` SHALL add `SF_ADMIN_USER` to group `docker`, and the plan SHALL say that members can get root without a
password. When there is no such user and `admin-user` is not selected, validation SHALL fail before any change.

#### Scenario: Admin can use Docker
- **WHEN** `docker` is applied twice
- **THEN** the admin is in group `docker` and the second run changes no file content

### Requirement: Docker doctor and uninstall
`doctor` SHALL check that the `docker` service is active, that Compose v2 answers, that the admin is in group `docker`
and that `daemon.json` still holds the settings above. `uninstall docker` SHALL purge the packages and remove the apt
source, its key and `daemon.json`, and SHALL keep `/var/lib/docker`.

#### Scenario: Uninstall keeps data
- **WHEN** `uninstall docker` runs with a named volume present
- **THEN** the packages are gone and `/var/lib/docker` still holds the volume
