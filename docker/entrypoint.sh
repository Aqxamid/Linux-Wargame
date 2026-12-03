#!/usr/bin/env bash
set -euo pipefail

log() {
    printf '[bandit-entrypoint] %s\n' "$*"
}

fail() {
    printf '[bandit-entrypoint] ERROR: %s\n' "$*" >&2
    exit 1
}

log "Starting container initialization..."

# Ensure privilege-separation directory for sshd exists
mkdir -p /var/run/sshd
chmod 0755 /var/run/sshd

# Enforce root-only protection over admin source and secret mount parent
chown root:root /etc/bandit /opt/bandit
chmod 0700 /etc/bandit /opt/bandit

# Deploy static website files cleanly from immutable source
if [[ ! -d /opt/bandit/website ]]; then
    fail "Website source directory /opt/bandit/website is missing."
fi
find /var/www/bandit -mindepth 1 -delete
cp -a /opt/bandit/website/. /var/www/bandit/
chown -R root:www-data /var/www/bandit
find /var/www/bandit -type d -exec chmod 0755 {} +
find /var/www/bandit -type f -exec chmod 0644 {} +

# Execute environment initialization/reset script once installed (Phases 2-4)
if [[ -x /opt/bandit/scripts/initialize.sh ]]; then
    log "Running initialization and reset script..."
    if ! /opt/bandit/scripts/initialize.sh; then
        fail "Environment initialization failed; aborting service startup."
    fi
else
    log "No /opt/bandit/scripts/initialize.sh present (Phase 1 base mode)."
fi

# Validate service configurations before exposing ports
log "Validating OpenSSH configuration..."
/usr/sbin/sshd -t || fail "OpenSSH configuration test failed."

log "Validating Nginx configuration..."
/usr/sbin/nginx -t -c /etc/nginx/nginx.conf || fail "Nginx configuration test failed."

log "Starting Supervisor (sshd + nginx)..."
exec /usr/bin/supervisord -n -c /etc/supervisor/supervisord.conf
