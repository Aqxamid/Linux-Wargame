FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

# Un-exclude man pages so `man <command>` works inside participant SSH sessions,
# then install infrastructure services and core Linux challenge utilities first
# so later edits to challenges or website layers reuse cached apt layers offline.
RUN find /etc/dpkg/dpkg.cfg.d -type f -exec sed -i '\|/usr/share/man|d' {} + \
    && apt-get update && apt-get install -y --no-install-recommends --reinstall \
    openssh-server \
    openssh-client \
    nginx \
    supervisor \
    python3 \
    python3-yaml \
    ca-certificates \
    man-db \
    manpages \
    binutils \
    bash \
    coreutils \
    findutils \
    grep \
    sed \
    gawk \
    diffutils \
    file \
    less \
    nano \
    vim-tiny \
    tar \
    gzip \
    bzip2 \
    xz-utils \
    zip \
    unzip \
    bsdextrautils \
    xxd \
    procps \
    iproute2 \
    netcat-openbsd \
    && rm -rf /var/lib/apt/lists/*

# Create isolated system, source, secret-mount, and runtime directories.
# /etc/bandit (0700 root:root) shields the bind-mounted ./secrets directory
# even when Windows Docker Desktop exposes NTFS files as 0777.
RUN mkdir -p \
        /var/run/sshd \
        /var/log/supervisor \
        /etc/bandit/secrets \
        /opt/bandit/scripts \
        /opt/bandit/config \
        /opt/bandit/challenges \
        /opt/bandit/website \
        /srv/bandit/challenges \
        /srv/bandit/participants \
        /var/www/bandit \
    && chown root:root /etc/bandit /etc/bandit/secrets \
        /opt/bandit /opt/bandit/scripts /opt/bandit/config /opt/bandit/challenges /opt/bandit/website \
    && chmod 0700 /etc/bandit /etc/bandit/secrets \
        /opt/bandit /opt/bandit/scripts /opt/bandit/config /opt/bandit/challenges /opt/bandit/website \
    && chmod 0755 /var/run/sshd \
    && chmod 0750 /var/log/supervisor \
    && chown root:root /srv/bandit /srv/bandit/challenges /srv/bandit/participants \
    && chmod 0711 /srv/bandit /srv/bandit/challenges /srv/bandit/participants \
    && chown root:www-data /var/www/bandit \
    && chmod 0755 /var/www/bandit

# Create the managed participant SSH group and shift default UID/GID ranges
# above 20000 so container participant UIDs do not collide with host/WSL2 UIDs
# when RLIMIT_NPROC is enforced in a shared kernel.
RUN sed -i -e 's/^UID_MIN[[:space:]]\+.*/UID_MIN\t\t\t20000/' \
           -e 's/^GID_MIN[[:space:]]\+.*/GID_MIN\t\t\t20000/' /etc/login.defs \
    && groupadd -f -g 20000 bandit-players

# Apply per-participant PAM resource limits to prevent single-user PID/disk exhaustion
RUN printf '%s\n' \
    '# Per-participant limits inside shared container' \
    '@bandit-players soft nproc 64' \
    '@bandit-players hard nproc 128' \
    '@bandit-players soft nofile 256' \
    '@bandit-players hard nofile 512' \
    '@bandit-players hard fsize 102400' \
    > /etc/security/limits.d/bandit.conf \
    && chmod 0644 /etc/security/limits.d/bandit.conf

# Generate persistent image SSH host keys so container restarts do not trigger
# host key mismatch warnings on participant Ubuntu VMs
RUN ssh-keygen -A

# Remove Debian default Nginx site config to avoid port 80 conflicts
RUN rm -f /etc/nginx/sites-enabled/default /etc/nginx/sites-available/default

# Copy service configurations and entrypoint
COPY docker/sshd_config /etc/ssh/sshd_config
COPY docker/nginx.conf /etc/nginx/nginx.conf
COPY docker/supervisord.conf /etc/supervisor/supervisord.conf
COPY docker/entrypoint.sh /usr/local/bin/bandit-entrypoint.sh

# Copy centralized configuration, provisioning scripts, challenge definitions, and website source
COPY config/ /opt/bandit/config/
COPY scripts/ /opt/bandit/scripts/
COPY challenges/ /opt/bandit/challenges/
COPY website/ /opt/bandit/website/

# Normalize line endings on text scripts/configs (leaving binary challenge assets untouched) and enforce permissions
RUN sed -i 's/\r$//' \
        /etc/ssh/sshd_config \
        /etc/nginx/nginx.conf \
        /etc/supervisor/supervisord.conf \
        /usr/local/bin/bandit-entrypoint.sh \
    && find /opt/bandit/config /opt/bandit/scripts -type f -exec sed -i 's/\r$//' {} + \
    && find /opt/bandit/challenges -type f \( -name 'setup.sh' -o -name 'challenge.md' \) -exec sed -i 's/\r$//' {} + \
    && chown root:root \
        /etc/ssh/sshd_config \
        /etc/nginx/nginx.conf \
        /etc/supervisor/supervisord.conf \
        /usr/local/bin/bandit-entrypoint.sh \
    && chown -R root:root /opt/bandit/config /opt/bandit/scripts /opt/bandit/challenges \
    && chmod 0644 /etc/ssh/sshd_config /etc/nginx/nginx.conf /etc/supervisor/supervisord.conf \
    && chmod 0755 /usr/local/bin/bandit-entrypoint.sh \
    && find /opt/bandit/config /opt/bandit/scripts /opt/bandit/challenges -type d -exec chmod 0700 {} + \
    && find /opt/bandit/config /opt/bandit/scripts /opt/bandit/challenges -type f -exec chmod 0600 {} + \
    && find /opt/bandit/scripts -type f -name '*.sh' -exec chmod 0700 {} + \
    && find /opt/bandit/challenges -type f -name 'setup.sh' -exec chmod 0700 {} +

EXPOSE 22 80

ENTRYPOINT ["/usr/local/bin/bandit-entrypoint.sh"]
