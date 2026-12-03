#!/usr/bin/env bash
set -euo pipefail

umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# Support execution both inside container (/opt/bandit) and directly from host repo
if [[ -z "${BANDIT_CONFIG_DIR:-}" && ! -d /opt/bandit/config ]]; then
    BANDIT_CONFIG_DIR="${REPO_ROOT}/config"
fi
if [[ -z "${BANDIT_SECRETS_DIR:-}" && ! -d /etc/bandit/secrets ]]; then
    BANDIT_SECRETS_DIR="${REPO_ROOT}/secrets"
fi

# shellcheck source=/opt/bandit/scripts/common.sh
source "${SCRIPT_DIR}/common.sh"

FORCE=0
PASSWORD_LEN=12
INITIAL_PASSWORD=""
OUTPUT_FILE="${BANDIT_SECRETS_DIR}/initial-credentials.csv"
WITH_CHALLENGES=0
CHALLENGES_ONLY=0
SHARED_CHALLENGES=0

usage() {
    cat <<'EOF'
Usage: generate-credentials.sh [OPTIONS]

Generates initial Level 0 passwords for every configured participant and writes
an administrator-only CSV file (never stored inside the website root).

Options:
  --force                  Overwrite existing secret files
  --length N               Password length between 8 and 64 (default: 12)
  --initial-password PASS  Use a shared starter password for Level 0 accounts
  --output PATH            Output CSV path (default: <secrets>/initial-credentials.csv)
  --with-challenges        Also generate per-participant challenge passwords
  --challenges-only        Only generate secrets/challenge-passwords.conf
  --shared-challenges      Generate one shared password per level instead of per-participant
  -h, --help               Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --force)
            FORCE=1
            shift
            ;;
        --length)
            PASSWORD_LEN="${2:-}"
            shift 2
            ;;
        --initial-password)
            INITIAL_PASSWORD="${2:-}"
            shift 2
            ;;
        --output)
            OUTPUT_FILE="${2:-}"
            shift 2
            ;;
        --with-challenges)
            WITH_CHALLENGES=1
            shift
            ;;
        --challenges-only)
            WITH_CHALLENGES=1
            CHALLENGES_ONLY=1
            shift
            ;;
        --shared-challenges)
            SHARED_CHALLENGES=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            bandit_err "Unknown option: $1"
            usage >&2
            exit 1
            ;;
    esac
done

if [[ ! "${PASSWORD_LEN}" =~ ^[0-9]+$ ]] || (( PASSWORD_LEN < 8 || PASSWORD_LEN > 64 )); then
    bandit_err "Password length must be an integer between 8 and 64."
    exit 1
fi

if [[ -n "${INITIAL_PASSWORD}" ]] && [[ "${INITIAL_PASSWORD}" =~ [[:cntrl:][:space:],] ]]; then
    bandit_err "--initial-password must not contain whitespace, commas, or control characters."
    exit 1
fi

get_first_suffix() {
    local manifest="${BANDIT_CONFIG_DIR}/manifest.yaml"
    if [[ -f "${manifest}" ]]; then
        if command -v python3 >/dev/null 2>&1 && python3 -c "import yaml" >/dev/null 2>&1; then
            bandit_list_level_suffixes | head -n 1
            return 0
        fi
        local parsed
        parsed="$(awk -F: '/^[[:space:]]*username_suffix:[[:space:]]*/ { gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); gsub(/["'\''\r]/, "", $2); print $2; exit }' "${manifest}")"
        if [[ -n "${parsed}" ]]; then
            printf '%s\n' "${parsed}"
            return 0
        fi
    fi
    printf 'l0\n'
}

get_all_level_ids() {
    local manifest="${BANDIT_CONFIG_DIR}/manifest.yaml"
    if [[ ! -f "${manifest}" ]]; then
        return 0
    fi
    if command -v python3 >/dev/null 2>&1 && python3 -c "import yaml" >/dev/null 2>&1; then
        local lvl_id _sfx _dir _setup _next_lvl
        while IFS=$'\t' read -r lvl_id _sfx _dir _setup _next_lvl; do
            printf '%s\n' "${lvl_id}"
        done < <(bandit_list_levels_tsv)
    else
        awk '
            /^[[:space:]]*- id:[[:space:]]*/ {
                sub(/^[[:space:]]*- id:[[:space:]]*/, ""); gsub(/["'\''\r ]/, ""); print $0
            }
        ' "${manifest}"
    fi
}

generate_password() {
    local length="$1"
    local charset="abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    local pw=""
    local chunk=""
    while (( ${#pw} < length )); do
        chunk="$(dd if=/dev/urandom bs=128 count=1 2>/dev/null | LC_ALL=C tr -dc "${charset}")"
        pw+="${chunk}"
    done
    printf '%s\n' "${pw:0:length}"
}

mapfile -t participants < <(bandit_list_participants)
first_suffix="$(get_first_suffix)"

if (( CHALLENGES_ONLY == 0 )); then
    if [[ -e "${OUTPUT_FILE}" && "${FORCE}" -ne 1 ]]; then
        bandit_err "Credential file already exists: ${OUTPUT_FILE}"
        bandit_err "Re-run with --force to regenerate passwords (existing distributed passwords will change)."
        exit 1
    fi

    mkdir -p "$(dirname "${OUTPUT_FILE}")"
    tmp_file="${OUTPUT_FILE}.tmp.$$"

    {
        printf 'participant,initial_username,initial_password\n'
        for p in "${participants[@]}"; do
            if [[ -n "${INITIAL_PASSWORD}" ]]; then
                pw="${INITIAL_PASSWORD}"
            else
                pw="$(generate_password "${PASSWORD_LEN}")"
            fi
            printf '%s,%s-%s,%s\n' "${p}" "${p}" "${first_suffix}" "${pw}"
        done
    } > "${tmp_file}"

    chmod 0600 "${tmp_file}"
    mv -f "${tmp_file}" "${OUTPUT_FILE}"
    chmod 0600 "${OUTPUT_FILE}" || true

    bandit_log "Generated initial credentials for ${#participants[@]} participant(s) -> ${OUTPUT_FILE}"
    bandit_log "Keep this file administrator-only and distribute credentials privately."
fi

if (( WITH_CHALLENGES == 1 )); then
    pw_conf="${BANDIT_SECRETS_DIR}/challenge-passwords.conf"
    if [[ -e "${pw_conf}" && "${FORCE}" -ne 1 ]]; then
        bandit_err "Challenge password file already exists: ${pw_conf}"
        bandit_err "Re-run with --force to overwrite."
        exit 1
    fi

    mapfile -t all_levels < <(get_all_level_ids)
    mkdir -p "$(dirname "${pw_conf}")"
    tmp_pw="${pw_conf}.tmp.$$"
    {
        if (( SHARED_CHALLENGES == 1 )); then
            printf '# Auto-generated administrator-only shared challenge passwords\n'
            for lvl_id in "${all_levels[@]}"; do
                pw="$(generate_password "${PASSWORD_LEN}")"
                printf '%s=%s\n' "${lvl_id}" "${pw}"
            done
        else
            printf '# Auto-generated administrator-only per-participant challenge passwords\n'
            for lvl_id in "${all_levels[@]}"; do
                printf '\n# %s\n' "${lvl_id}"
                for p in "${participants[@]}"; do
                    pw="$(generate_password "${PASSWORD_LEN}")"
                    printf '%s.%s=%s\n' "${lvl_id}" "${p}" "${pw}"
                done
            done
        fi
    } > "${tmp_pw}"

    chmod 0600 "${tmp_pw}"
    mv -f "${tmp_pw}" "${pw_conf}"
    chmod 0600 "${pw_conf}" || true

    bandit_log "Generated challenge passwords for ${#all_levels[@]} level(s) across ${#participants[@]} participant(s) -> ${pw_conf}"
fi
