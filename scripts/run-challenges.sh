#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/opt/bandit/scripts/common.sh
source "${SCRIPT_DIR}/common.sh"

bandit_log "Executing challenge setup scripts..."

# Recreate runtime challenges directory cleanly without exposing /opt/bandit source
rm -rf "${BANDIT_CHALLENGES_DIR}"
mkdir -p "${BANDIT_CHALLENGES_DIR}"
chown root:root "${BANDIT_CHALLENGES_DIR}"
chmod 0711 "${BANDIT_CHALLENGES_DIR}"

mapfile -t participants < <(bandit_list_participants)
bandit_load_challenge_passwords

declare -a level_records=()
declare -A suffix_by_id=()

while IFS=$'\t' read -r lvl_id sfx rel_dir setup_name next_lvl; do
    level_records+=("${lvl_id}"$'\t'"${sfx}"$'\t'"${rel_dir}"$'\t'"${setup_name}"$'\t'"${next_lvl}")
    suffix_by_id["${lvl_id}"]="${sfx}"
done < <(bandit_list_levels_tsv)

for rec in "${level_records[@]}"; do
    IFS=$'\t' read -r lvl_id sfx rel_dir setup_name next_lvl <<< "${rec}"

    src_dir="${BANDIT_OPT_DIR}/${rel_dir}"
    files_dir="${src_dir}/files"
    setup_script="${src_dir}/${setup_name}"
    runtime_dir="${BANDIT_CHALLENGES_DIR}/${lvl_id}"

    mkdir -p "${runtime_dir}"
    chown root:root "${runtime_dir}"
    chmod 0711 "${runtime_dir}"

    next_id=""
    next_sfx=""
    if [[ "${next_lvl}" != "-" ]]; then
        next_id="${next_lvl}"
        next_sfx="${suffix_by_id[${next_lvl}]}"
    fi

    for idx in "${!participants[@]}"; do
        participant="${participants[${idx}]}"
        curr_user="${participant}-${sfx}"
        curr_home="${BANDIT_PARTICIPANTS_DIR}/${curr_user}"
        next_user=""
        next_pw=""

        if [[ -n "${next_id}" ]]; then
            next_user="${participant}-${next_sfx}"
            next_pw="$(bandit_get_challenge_password "${lvl_id}" "${participant}")"
        elif bandit_get_challenge_password "${lvl_id}" "${participant}" >/dev/null 2>&1; then
            next_pw="$(bandit_get_challenge_password "${lvl_id}" "${participant}")"
        fi

        is_first=0
        if (( idx == 0 )); then
            is_first=1
        fi

        (
            export BANDIT_LEVEL_ID="${lvl_id}"
            export BANDIT_LEVEL_SUFFIX="${sfx}"
            export BANDIT_PARTICIPANT="${participant}"
            export BANDIT_USER="${curr_user}"
            export BANDIT_HOME="${curr_home}"
            export BANDIT_FILES_DIR="${files_dir}"
            export BANDIT_CHALLENGE_RUNTIME_DIR="${runtime_dir}"
            export BANDIT_NEXT_LEVEL_ID="${next_id}"
            export BANDIT_NEXT_USER="${next_user}"
            export BANDIT_NEXT_PASSWORD="${next_pw}"
            export BANDIT_IS_FIRST_PARTICIPANT="${is_first}"
            bash "${setup_script}"
        )
        unset next_pw
    done
done

bandit_log "Challenge setup complete (${#level_records[@]} level(s) across ${#participants[@]} participant(s))."
