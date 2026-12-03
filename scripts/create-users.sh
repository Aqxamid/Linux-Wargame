#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/opt/bandit/scripts/common.sh
source "${SCRIPT_DIR}/common.sh"

bandit_log "Provisioning participant accounts..."

groupadd -f "${BANDIT_GROUP}"

mkdir -p "${BANDIT_PARTICIPANTS_DIR}"
chown root:root "${BANDIT_PARTICIPANTS_DIR}"
chmod 0711 "${BANDIT_PARTICIPANTS_DIR}"

mapfile -t participants < <(bandit_list_participants)

declare -a level_ids=()
declare -A suffix_by_id=()
declare -A prev_level_by_id=()

while IFS=$'\t' read -r lvl_id sfx _dir _setup next_lvl; do
    level_ids+=("${lvl_id}")
    suffix_by_id["${lvl_id}"]="${sfx}"
    if [[ "${next_lvl}" != "-" ]]; then
        prev_level_by_id["${next_lvl}"]="${lvl_id}"
    fi
done < <(bandit_list_levels_tsv)

first_level_id="${level_ids[0]}"

# Load initial entry credentials
cred_file="${BANDIT_SECRETS_DIR}/initial-credentials.csv"
declare -A initial_passwords=()
line_num=0
while IFS= read -r raw_line || [[ -n "${raw_line}" ]]; do
    line_num=$((line_num + 1))
    line="${raw_line%$'\r'}"
    [[ -z "${line}" || ${line_num} -eq 1 ]] && continue
    IFS=',' read -r csv_participant _csv_user csv_password <<< "${line}"
    initial_passwords["${csv_participant}"]="${csv_password}"
done < "${cred_file}"

bandit_load_challenge_passwords

created_count=0
updated_count=0

for p in "${participants[@]}"; do
    for lvl_id in "${level_ids[@]}"; do
        sfx="${suffix_by_id[${lvl_id}]}"
        username="${p}-${sfx}"
        home_dir="${BANDIT_PARTICIPANTS_DIR}/${username}"

        if id -u "${username}" >/dev/null 2>&1; then
            mkdir -p "${home_dir}"
            groupadd -f -K GID_MIN=20001 "${username}"
            usermod -d "${home_dir}" -s /bin/bash -g "${username}" -G "${BANDIT_GROUP}" "${username}"
            updated_count=$((updated_count + 1))
        else
            useradd -m -d "${home_dir}" -s /bin/bash -U -K UID_MIN=20001 -K GID_MIN=20001 -G "${BANDIT_GROUP}" "${username}"
            created_count=$((created_count + 1))
        fi

        chown -R "${username}:${username}" "${home_dir}"
        chmod 0700 "${home_dir}"

        # Assign initial password to entry level or progression password from previous level
        if [[ "${lvl_id}" == "${first_level_id}" ]]; then
            printf '%s:%s\n' "${username}" "${initial_passwords[${p}]}" | chpasswd
        elif [[ -n "${prev_level_by_id[${lvl_id}]:-}" ]]; then
            prev_id="${prev_level_by_id[${lvl_id}]}"
            target_pw="$(bandit_get_challenge_password "${prev_id}" "${p}")"
            printf '%s:%s\n' "${username}" "${target_pw}" | chpasswd
        else
            passwd -l "${username}" >/dev/null 2>&1 || true
        fi
    done
done

bandit_log "Participant provisioning complete (created: ${created_count}, updated: ${updated_count})."
