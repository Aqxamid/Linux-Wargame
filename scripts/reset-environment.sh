#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/opt/bandit/scripts/common.sh
source "${SCRIPT_DIR}/common.sh"

bandit_log "Resetting managed runtime environment..."

# 1. Remove only explicitly managed participant accounts (members of bandit-players
#    with UID in managed range 20000..64999). Never touch system accounts or nobody.
if getent group "${BANDIT_GROUP}" >/dev/null 2>&1; then
    group_line="$(getent group "${BANDIT_GROUP}")"
    members_csv="${group_line##*:}"

    if [[ -n "${members_csv}" ]]; then
        IFS=',' read -r -a managed_users <<< "${members_csv}"
        for username in "${managed_users[@]}"; do
            [[ -z "${username}" ]] && continue
            if ! id -u "${username}" >/dev/null 2>&1; then
                continue
            fi

            uid="$(id -u "${username}")"
            if [[ "${username}" == "root" ]] || (( uid < 20000 || uid >= 65000 )); then
                bandit_err "Refusing to delete non-managed account '${username}' (uid=${uid})."
                exit 1
            fi

            # Stop any lingering user processes if reset is invoked outside cold boot
            pkill -KILL -u "${uid}" >/dev/null 2>&1 || true

            userdel -f -r "${username}" >/dev/null 2>&1 || true

            if getent group "${username}" >/dev/null 2>&1; then
                gid="$(getent group "${username}" | cut -d: -f3)"
                if (( gid >= 20000 && gid < 65000 )); then
                    groupdel "${username}" >/dev/null 2>&1 || true
                fi
            fi
        done
    fi
fi

# 2. Wipe runtime participant homes and runtime challenge artifacts cleanly
rm -rf "${BANDIT_PARTICIPANTS_DIR}" "${BANDIT_CHALLENGES_DIR}"
mkdir -p "${BANDIT_PARTICIPANTS_DIR}" "${BANDIT_CHALLENGES_DIR}"
chown root:root "${BANDIT_SRV_DIR}" "${BANDIT_PARTICIPANTS_DIR}" "${BANDIT_CHALLENGES_DIR}"
chmod 0711 "${BANDIT_SRV_DIR}" "${BANDIT_PARTICIPANTS_DIR}" "${BANDIT_CHALLENGES_DIR}"

# 3. Clean shared scratch areas (/tmp, /var/tmp, /dev/shm, /var/mail) while preserving sticky modes
for scratch_dir in /tmp /var/tmp /dev/shm; do
    if [[ -d "${scratch_dir}" ]]; then
        find "${scratch_dir}" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
        chmod 1777 "${scratch_dir}"
    fi
done

if [[ -d /var/mail ]]; then
    find /var/mail -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
fi

bandit_log "Managed runtime environment reset complete."
