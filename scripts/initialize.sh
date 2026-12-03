#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/opt/bandit/scripts/common.sh
source "${SCRIPT_DIR}/common.sh"

bandit_log "=== Bandit LAN Initialization Starting ==="

# Validate first so invalid configuration aborts before altering state or exposing services
"${SCRIPT_DIR}/validate-config.sh"
"${SCRIPT_DIR}/reset-environment.sh"
"${SCRIPT_DIR}/create-users.sh"
"${SCRIPT_DIR}/run-challenges.sh"
"${SCRIPT_DIR}/setup-permissions.sh"

bandit_log "=== Bandit LAN Initialization Complete ==="
