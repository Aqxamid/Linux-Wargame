#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/opt/bandit/scripts/common.sh
source "${SCRIPT_DIR}/common.sh"

bandit_log "Enforcing security boundaries and account permissions..."

# 1. Admin-only directories and scripts
chown root:root /etc/bandit "${BANDIT_OPT_DIR}"
chmod 0700 /etc/bandit "${BANDIT_OPT_DIR}"

for subdir in config scripts challenges website; do
    if [[ -d "${BANDIT_OPT_DIR}/${subdir}" ]]; then
        chown -R root:root "${BANDIT_OPT_DIR}/${subdir}"
        find "${BANDIT_OPT_DIR}/${subdir}" -type d -exec chmod 0700 {} +
        find "${BANDIT_OPT_DIR}/${subdir}" -type f -exec chmod 0600 {} +
    fi
done

if [[ -d "${BANDIT_OPT_DIR}/scripts" ]]; then
    find "${BANDIT_OPT_DIR}/scripts" -type f -name '*.sh' -exec chmod 0700 {} +
fi
if [[ -d "${BANDIT_OPT_DIR}/challenges" ]]; then
    find "${BANDIT_OPT_DIR}/challenges" -type f -name 'setup.sh' -exec chmod 0700 {} +
fi

# 2. Runtime directories (traverse-only for unprivileged users so sibling accounts stay unlisted)
chown root:root "${BANDIT_SRV_DIR}" "${BANDIT_PARTICIPANTS_DIR}" "${BANDIT_CHALLENGES_DIR}"
chmod 0711 "${BANDIT_SRV_DIR}" "${BANDIT_PARTICIPANTS_DIR}" "${BANDIT_CHALLENGES_DIR}"

# 3. Static web root
if [[ -d "${BANDIT_WEB_DIR}" ]]; then
    chown -R root:www-data "${BANDIT_WEB_DIR}"
    find "${BANDIT_WEB_DIR}" -type d -exec chmod 0755 {} +
    find "${BANDIT_WEB_DIR}" -type f -exec chmod 0644 {} +
fi

# 4. System auth and SSH configs
chown root:shadow /etc/shadow
chmod 0640 /etc/shadow
chown root:root /etc/ssh/sshd_config /etc/security/limits.d/bandit.conf
chmod 0644 /etc/ssh/sshd_config /etc/security/limits.d/bandit.conf

# 5. Participant home directory boundaries and privilege audit
mapfile -t participants < <(bandit_list_participants)
mapfile -t suffixes < <(bandit_list_level_suffixes)

for p in "${participants[@]}"; do
    for sfx in "${suffixes[@]}"; do
        username="${p}-${sfx}"
        home_dir="${BANDIT_PARTICIPANTS_DIR}/${username}"

        if ! id -u "${username}" >/dev/null 2>&1; then
            bandit_err "Expected managed user '${username}' does not exist."
            exit 1
        fi

        uid="$(id -u "${username}")"
        if (( uid == 0 )); then
            bandit_err "Managed user '${username}' must never have UID 0."
            exit 1
        fi

        user_groups="$(id -Gn "${username}")"
        for forbidden in root sudo wheel adm shadow staff www-data operator; do
            if [[ " ${user_groups} " == *" ${forbidden} "* ]]; then
                bandit_err "Managed user '${username}' belongs to forbidden group '${forbidden}'."
                exit 1
            fi
        done

        if [[ ! -d "${home_dir}" ]]; then
            bandit_err "Home directory missing for '${username}': ${home_dir}"
            exit 1
        fi

        chown "${username}:${username}" "${home_dir}"
        chmod 0700 "${home_dir}"
    done
done

bandit_log "Permissions and privilege audit passed."
