#!/usr/bin/env bash
# Level 00 Provisioning Script
# Creates ~/start_here.note containing the participant's unique Level 1 password.

set -euo pipefail

if [[ -z "${BANDIT_NEXT_PASSWORD:-}" ]]; then
    echo "ERROR: BANDIT_NEXT_PASSWORD is required for ${BANDIT_LEVEL_ID}" >&2
    exit 1
fi

cat <<EOF > "${BANDIT_HOME}/start_here.note"
Welcome to Linux Wargame, ${BANDIT_PARTICIPANT}!

Your password for the next level is:
${BANDIT_NEXT_PASSWORD}
EOF

chown "${BANDIT_USER}:${BANDIT_USER}" "${BANDIT_HOME}/start_here.note"
chmod 0644 "${BANDIT_HOME}/start_here.note"
