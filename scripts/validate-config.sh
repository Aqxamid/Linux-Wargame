#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/opt/bandit/scripts/common.sh
source "${SCRIPT_DIR}/common.sh"

bandit_log "Validating Bandit LAN configuration..."

# 1. Validate participant roster
mapfile -t participants < <(bandit_list_participants)
bandit_log "Validated ${#participants[@]} participant(s) from $(bandit_resolve_participants_config)."

# 2. Validate central challenge manifest (config/manifest.yaml)
manifest="${BANDIT_CONFIG_DIR}/manifest.yaml"
if [[ ! -f "${manifest}" || ! -r "${manifest}" ]]; then
    bandit_err "Missing or unreadable manifest file: ${manifest}"
    exit 1
fi

declare -A level_suffix_by_id=()
declare -A level_next_by_id=()
declare -A incoming_targets=()
declare -a level_ids=()
declare -a suffixes=()
need_challenge_passwords=0

while IFS=$'\t' read -r lvl_id sfx rel_dir setup_name next_lvl; do
    if [[ ! "${lvl_id}" =~ ^[a-z0-9][a-z0-9_-]{0,31}$ ]]; then
        bandit_err "Invalid level id '${lvl_id}' in ${manifest}."
        exit 1
    fi
    if [[ -n "${level_suffix_by_id[${lvl_id}]:-}" ]]; then
        bandit_err "Duplicate level id '${lvl_id}' in ${manifest}."
        exit 1
    fi
    if [[ ! "${sfx}" =~ ^[a-z0-9][a-z0-9_-]{0,7}$ ]]; then
        bandit_err "Invalid username_suffix '${sfx}' for '${lvl_id}' in ${manifest}."
        exit 1
    fi

    # Prevent path traversal outside /opt/bandit/challenges
    if [[ "${rel_dir}" == /* || "${rel_dir}" == *..* || "${rel_dir}" != challenges/* ]]; then
        bandit_err "Invalid challenge directory '${rel_dir}' for '${lvl_id}'. Must be relative under challenges/."
        exit 1
    fi
    if [[ -z "${setup_name}" || "${setup_name}" == */* || "${setup_name}" == *..* ]]; then
        bandit_err "Invalid setup filename '${setup_name}' for '${lvl_id}'."
        exit 1
    fi

    abs_dir="${BANDIT_OPT_DIR}/${rel_dir}"
    abs_setup="${abs_dir}/${setup_name}"
    abs_doc="${abs_dir}/challenge.md"

    if [[ ! -d "${abs_dir}" ]]; then
        bandit_err "Challenge directory not found: ${abs_dir}"
        exit 1
    fi
    if [[ ! -f "${abs_doc}" ]]; then
        bandit_err "Missing challenge.md in ${abs_dir}"
        exit 1
    fi
    if [[ ! -f "${abs_setup}" ]]; then
        bandit_err "Missing setup script: ${abs_setup}"
        exit 1
    fi

    level_suffix_by_id["${lvl_id}"]="${sfx}"
    level_next_by_id["${lvl_id}"]="${next_lvl}"
    level_ids+=("${lvl_id}")
    suffixes+=("${sfx}")

    if [[ "${next_lvl}" != "-" ]]; then
        need_challenge_passwords=1
    fi
done < <(bandit_list_levels_tsv)

if (( ${#level_ids[@]} == 0 )); then
    bandit_err "No levels defined in ${manifest}."
    exit 1
fi

# Verify unique suffixes
seen_suffixes=" "
for sfx in "${suffixes[@]}"; do
    if [[ "${seen_suffixes}" == *" ${sfx} "* ]]; then
        bandit_err "Duplicate username_suffix '${sfx}' in ${manifest}."
        exit 1
    fi
    seen_suffixes+="${sfx} "
done

# Verify progression links (no dangling targets, self-loops, duplicate targets, or cycles)
for lvl_id in "${level_ids[@]}"; do
    next_lvl="${level_next_by_id[${lvl_id}]}"
    if [[ "${next_lvl}" == "-" ]]; then
        continue
    fi
    if [[ "${next_lvl}" == "${lvl_id}" ]]; then
        bandit_err "Level '${lvl_id}' cannot reference itself as next_level."
        exit 1
    fi
    if [[ -z "${level_suffix_by_id[${next_lvl}]:-}" ]]; then
        bandit_err "Level '${lvl_id}' references unknown next_level '${next_lvl}'."
        exit 1
    fi
    if [[ -n "${incoming_targets[${next_lvl}]:-}" ]]; then
        bandit_err "Multiple levels target next_level '${next_lvl}'."
        exit 1
    fi
    incoming_targets["${next_lvl}"]="${lvl_id}"
done

# Cycle detection along progression chains
for lvl_id in "${level_ids[@]}"; do
    curr="${lvl_id}"
    visited=" ${curr} "
    while [[ "${level_next_by_id[${curr}]}" != "-" ]]; do
        curr="${level_next_by_id[${curr}]}"
        if [[ "${visited}" == *" ${curr} "* ]]; then
            bandit_err "Cycle detected in manifest.yaml progression chain involving '${curr}'."
            exit 1
        fi
        visited+="${curr} "
    done
done

# Ensure every derived Linux account username fits within 32 chars
for p in "${participants[@]}"; do
    for sfx in "${suffixes[@]}"; do
        acct="${p}-${sfx}"
        if (( ${#acct} > 32 )); then
            bandit_err "Account name '${acct}' exceeds Linux 32-character limit."
            exit 1
        fi
    done
done

# 3. Validate initial participant credentials secret file
cred_file="${BANDIT_SECRETS_DIR}/initial-credentials.csv"
if [[ ! -f "${cred_file}" || ! -r "${cred_file}" ]]; then
    bandit_err "Missing or unreadable credential file: ${cred_file}"
    bandit_err "Generate it before starting the server using scripts/generate-credentials.sh."
    exit 1
fi

first_suffix="${suffixes[0]}"
declare -A cred_passwords=()
line_num=0

while IFS= read -r raw_line || [[ -n "${raw_line}" ]]; do
    line_num=$((line_num + 1))
    line="${raw_line%$'\r'}"
    [[ -z "${line}" ]] && continue

    if (( line_num == 1 )); then
        if [[ "${line}" != "participant,initial_username,initial_password" ]]; then
            bandit_err "Invalid CSV header in ${cred_file}. Expected: participant,initial_username,initial_password"
            exit 1
        fi
        continue
    fi

    IFS=',' read -r csv_participant csv_username csv_password extra <<< "${line}"
    if [[ -n "${extra:-}" || -z "${csv_participant:-}" || -z "${csv_username:-}" || -z "${csv_password:-}" ]]; then
        bandit_err "Malformed entry at line ${line_num} in ${cred_file}."
        exit 1
    fi

    expected_user="${csv_participant}-${first_suffix}"
    if [[ "${csv_username}" != "${expected_user}" ]]; then
        bandit_err "Username mismatch at line ${line_num} in ${cred_file}: expected '${expected_user}', got '${csv_username}'."
        exit 1
    fi

    if [[ "${csv_password}" =~ [[:cntrl:][:space:]] ]]; then
        bandit_err "Invalid whitespace or control character in password for '${csv_participant}' at line ${line_num}."
        exit 1
    fi

    cred_passwords["${csv_participant}"]="${csv_password}"
done < "${cred_file}"

for p in "${participants[@]}"; do
    if [[ -z "${cred_passwords[${p}]:-}" ]]; then
        bandit_err "Missing initial credential entry for participant '${p}' in ${cred_file}."
        exit 1
    fi
done

# 4. Validate challenge progression secrets
pw_file="${BANDIT_SECRETS_DIR}/challenge-passwords.conf"
if (( need_challenge_passwords == 1 )); then
    if [[ ! -f "${pw_file}" || ! -r "${pw_file}" ]]; then
        bandit_err "Missing or unreadable challenge password file: ${pw_file}"
        bandit_err "Copy config/challenge-passwords.example to secrets/challenge-passwords.conf (or run generate-credentials.sh --with-challenges)."
        exit 1
    fi

    bandit_load_challenge_passwords || exit 1

    # Validate keys and values without printing secrets
    for key in "${!BANDIT_CHALLENGE_PASSWORDS[@]}"; do
        val="${BANDIT_CHALLENGE_PASSWORDS[${key}]}"
        if [[ -z "${val}" || "${val}" =~ [[:cntrl:][:space:]] ]]; then
            bandit_err "Password for '${key}' in ${pw_file} must be non-empty without whitespace or control characters."
            exit 1
        fi
        if [[ "${val}" == CHANGE_ME_* ]]; then
            bandit_err "Placeholder password for '${key}' in ${pw_file} must be replaced before startup."
            exit 1
        fi

        if [[ "${key}" == *.* ]]; then
            key_lvl="${key%%.*}"
            key_part="${key#*.}"
            if [[ -z "${level_suffix_by_id[${key_lvl}]:-}" ]]; then
                bandit_err "Override '${key}' in ${pw_file} references unknown level '${key_lvl}'."
                exit 1
            fi
            if ! printf '%s\n' "${participants[@]}" | grep -Fxq "${key_part}"; then
                bandit_err "Override '${key}' in ${pw_file} references unknown participant '${key_part}'."
                exit 1
            fi
        else
            if [[ -z "${level_suffix_by_id[${key}]:-}" ]]; then
                bandit_err "Entry '${key}' in ${pw_file} references unknown level '${key}'."
                exit 1
            fi
        fi
    done

    for lvl_id in "${level_ids[@]}"; do
        if [[ "${level_next_by_id[${lvl_id}]}" != "-" ]]; then
            for p in "${participants[@]}"; do
                if ! bandit_get_challenge_password "${lvl_id}" "${p}" >/dev/null; then
                    bandit_err "Missing challenge progression password for '${lvl_id}' (participant '${p}') in ${pw_file}."
                    exit 1
                fi
            done
        fi
    done
fi

bandit_log "Configuration validation succeeded (${#participants[@]} participants, ${#level_ids[@]} levels)."
