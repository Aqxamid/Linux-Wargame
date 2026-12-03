#!/usr/bin/env bash
# Shared helper functions for Bandit LAN provisioning and validation scripts.
# Must be sourced, not executed directly.

BANDIT_OPT_DIR="${BANDIT_OPT_DIR:-/opt/bandit}"
BANDIT_CONFIG_DIR="${BANDIT_CONFIG_DIR:-${BANDIT_OPT_DIR}/config}"
BANDIT_SECRETS_DIR="${BANDIT_SECRETS_DIR:-/etc/bandit/secrets}"
BANDIT_SRV_DIR="${BANDIT_SRV_DIR:-/srv/bandit}"
BANDIT_PARTICIPANTS_DIR="${BANDIT_PARTICIPANTS_DIR:-${BANDIT_SRV_DIR}/participants}"
BANDIT_CHALLENGES_DIR="${BANDIT_CHALLENGES_DIR:-${BANDIT_SRV_DIR}/challenges}"
BANDIT_WEB_DIR="${BANDIT_WEB_DIR:-/var/www/bandit}"
BANDIT_GROUP="${BANDIT_GROUP:-bandit-players}"

bandit_log() {
    printf '[bandit] %s\n' "$*"
}

bandit_warn() {
    printf '[bandit] WARNING: %s\n' "$*" >&2
}

bandit_err() {
    printf '[bandit] ERROR: %s\n' "$*" >&2
}

bandit_resolve_participants_config() {
    local conf_file="${BANDIT_CONFIG_DIR}/participants.conf"
    local example_file="${BANDIT_CONFIG_DIR}/participants.example"

    if [[ -f "${conf_file}" ]]; then
        printf '%s\n' "${conf_file}"
    elif [[ -f "${example_file}" ]]; then
        printf '%s\n' "${example_file}"
    else
        bandit_err "Missing participant configuration: neither ${conf_file} nor ${example_file} found."
        return 1
    fi
}

bandit_load_participants_config() {
    local cfg_path
    cfg_path="$(bandit_resolve_participants_config)" || return 1

    # Reset variables before reading config safely (key=value parser, no arbitrary eval)
    PARTICIPANT_MODE=""
    PARTICIPANT_PREFIX=""
    PARTICIPANT_COUNT=""
    PARTICIPANT_PADDING=""
    PARTICIPANT_LIST=""

    local line key val
    while IFS= read -r line || [[ -n "${line}" ]]; do
        line="${line%$'\r'}"
        # Skip blank lines and comments
        [[ -z "${line}" || "${line}" =~ ^[[:space:]]*# ]] && continue
        if [[ "${line}" =~ ^[[:space:]]*([A-Z0-9_]+)[[:space:]]*=(.*)$ ]]; then
            key="${BASH_REMATCH[1]}"
            val="${BASH_REMATCH[2]}"
            # Trim leading/trailing whitespace and optional surrounding quotes
            val="${val#"${val%%[![:space:]]*}"}"
            val="${val%"${val##*[![:space:]]}"}"
            if [[ "${val}" =~ ^\"(.*)\"$ || "${val}" =~ ^\'(.*)\'$ ]]; then
                val="${BASH_REMATCH[1]}"
            fi
            case "${key}" in
                PARTICIPANT_MODE) PARTICIPANT_MODE="${val}" ;;
                PARTICIPANT_PREFIX) PARTICIPANT_PREFIX="${val}" ;;
                PARTICIPANT_COUNT) PARTICIPANT_COUNT="${val}" ;;
                PARTICIPANT_PADDING) PARTICIPANT_PADDING="${val}" ;;
                PARTICIPANT_LIST) PARTICIPANT_LIST="${val}" ;;
                *)
                    bandit_err "Unknown key '${key}' in ${cfg_path}"
                    return 1
                    ;;
            esac
        else
            bandit_err "Invalid syntax in ${cfg_path}: ${line}"
            return 1
        fi
    done < "${cfg_path}"
}

bandit_validate_identifier() {
    local name="$1"
    # Safe POSIX/Linux username prefix: lowercase start, [a-z0-9_-], max 20 chars
    # (leaving room for -<level_suffix> within Linux's 32-char username limit).
    if [[ ! "${name}" =~ ^[a-z][a-z0-9_-]{0,19}$ ]]; then
        return 1
    fi
    return 0
}

bandit_list_participants() {
    bandit_load_participants_config || return 1

    local mode="${PARTICIPANT_MODE:-range}"
    local -a names=()

    case "${mode}" in
        range)
            local prefix="${PARTICIPANT_PREFIX:-student}"
            local count="${PARTICIPANT_COUNT:-}"
            local pad="${PARTICIPANT_PADDING:-2}"

            if ! bandit_validate_identifier "${prefix}"; then
                bandit_err "Invalid PARTICIPANT_PREFIX '${prefix}'. Use lowercase letters, digits, '_' or '-' (max 20 chars)."
                return 1
            fi
            if [[ ! "${count}" =~ ^[0-9]+$ ]] || (( count < 1 || count > 200 )); then
                bandit_err "Invalid PARTICIPANT_COUNT '${count}'. Must be an integer between 1 and 200."
                return 1
            fi
            if [[ ! "${pad}" =~ ^[0-9]+$ ]] || (( pad < 1 || pad > 4 )); then
                bandit_err "Invalid PARTICIPANT_PADDING '${pad}'. Must be an integer between 1 and 4."
                return 1
            fi

            local i formatted
            for (( i = 1; i <= count; i++ )); do
                printf -v formatted '%s%0*d' "${prefix}" "${pad}" "${i}"
                if ! bandit_validate_identifier "${formatted}"; then
                    bandit_err "Generated participant name '${formatted}' exceeds constraints."
                    return 1
                fi
                names+=("${formatted}")
            done
            ;;
        list)
            local raw="${PARTICIPANT_LIST//,/ }"
            local entry
            for entry in ${raw}; do
                if ! bandit_validate_identifier "${entry}"; then
                    bandit_err "Invalid participant name '${entry}' in PARTICIPANT_LIST."
                    return 1
                fi
                names+=("${entry}")
            done
            ;;
        *)
            bandit_err "Invalid PARTICIPANT_MODE '${mode}'. Expected 'range' or 'list'."
            return 1
            ;;
    esac

    if (( ${#names[@]} == 0 )); then
        bandit_err "Participant list is empty."
        return 1
    fi

    # Check for duplicate participant names
    local seen=" "
    local item
    for item in "${names[@]}"; do
        if [[ "${seen}" == *" ${item} "* ]]; then
            bandit_err "Duplicate participant name detected: '${item}'."
            return 1
        fi
        seen+="${item} "
    done

    printf '%s\n' "${names[@]}"
}

bandit_list_levels_tsv() {
    local manifest="${BANDIT_CONFIG_DIR}/manifest.yaml"
    if [[ ! -f "${manifest}" ]]; then
        bandit_err "Missing manifest file: ${manifest}"
        return 1
    fi

    python3 - "${manifest}" <<'PYEOF'
import sys, yaml

with open(sys.argv[1], "r", encoding="utf-8") as fh:
    data = yaml.safe_load(fh) or {}

levels = data.get("levels") or []
if not isinstance(levels, list) or not levels:
    sys.stderr.write("ERROR: manifest.yaml must define a non-empty 'levels' list.\n")
    sys.exit(1)

for lvl in levels:
    if not isinstance(lvl, dict):
        sys.stderr.write("ERROR: Each level entry in manifest.yaml must be a mapping.\n")
        sys.exit(1)
    lvl_id = str(lvl.get("id") or "").strip()
    suffix = str(lvl.get("username_suffix") or "").strip()
    directory = str(lvl.get("directory") or "").strip()
    setup = str(lvl.get("setup") or "").strip()
    nxt = lvl.get("next_level")
    next_level = "-" if nxt is None or str(nxt).strip() == "" else str(nxt).strip()
    print(f"{lvl_id}\t{suffix}\t{directory}\t{setup}\t{next_level}")
PYEOF
}

bandit_list_level_suffixes() {
    local manifest="${BANDIT_CONFIG_DIR}/manifest.yaml"
    if [[ -f "${manifest}" ]]; then
        local _id sfx _dir _setup _next
        while IFS=$'\t' read -r _id sfx _dir _setup _next; do
            printf '%s\n' "${sfx}"
        done < <(bandit_list_levels_tsv)
    else
        # Phase 2 baseline before Phase 3 adds config/manifest.yaml
        printf 'l0\n'
    fi
}

declare -gA BANDIT_CHALLENGE_PASSWORDS=()

bandit_load_challenge_passwords() {
    local pw_file="${BANDIT_SECRETS_DIR}/challenge-passwords.conf"
    BANDIT_CHALLENGE_PASSWORDS=()

    if [[ ! -f "${pw_file}" ]]; then
        return 0
    fi

    local line key val
    while IFS= read -r line || [[ -n "${line}" ]]; do
        line="${line%$'\r'}"
        [[ -z "${line}" || "${line}" =~ ^[[:space:]]*# ]] && continue
        if [[ "${line}" =~ ^[[:space:]]*([a-z0-9][a-z0-9_.-]*)[[:space:]]*=(.*)$ ]]; then
            key="${BASH_REMATCH[1]}"
            val="${BASH_REMATCH[2]}"
            val="${val#"${val%%[![:space:]]*}"}"
            val="${val%"${val##*[![:space:]]}"}"
            BANDIT_CHALLENGE_PASSWORDS["${key}"]="${val}"
        else
            bandit_err "Invalid syntax in ${pw_file}: ${line}"
            return 1
        fi
    done < "${pw_file}"
}

bandit_get_challenge_password() {
    local level_id="$1"
    local participant="$2"
    local specific_key="${level_id}.${participant}"

    if [[ -n "${BANDIT_CHALLENGE_PASSWORDS[${specific_key}]:-}" ]]; then
        printf '%s\n' "${BANDIT_CHALLENGE_PASSWORDS[${specific_key}]}"
    elif [[ -n "${BANDIT_CHALLENGE_PASSWORDS[${level_id}]:-}" ]]; then
        printf '%s\n' "${BANDIT_CHALLENGE_PASSWORDS[${level_id}]}"
    else
        return 1
    fi
}
