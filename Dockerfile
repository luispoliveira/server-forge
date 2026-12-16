# Test image: Ubuntu with systemd as PID 1 and the working tree committed into /src.
# Run privileged with the host cgroup namespace (see tests/run.sh).
ARG BASE=ubuntu:24.04
FROM ${BASE}
ENV DEBIAN_FRONTEND=noninteractive container=docker
RUN apt-get update \
 && apt-get install -y --no-install-recommends systemd systemd-sysv dbus openssh-server sudo git curl ca-certificates iproute2 tzdata \
 && rm -rf /var/lib/apt/lists/*
COPY . /src
RUN cd /src && rm -rf .git && git init -q -b main && git add -A \
 && git -c user.name=test -c user.email=test@localhost commit -qm "working tree"
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
