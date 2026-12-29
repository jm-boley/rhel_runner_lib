# shellcheck shell=bash
# runner.sh

[[ -z "${_LIB_CORE_SOURCED:-}" ]] && return 70
[[ -n "${_LIB_RUNNER_SOURCED:-}" ]] && return 0
declare -ir _LIB_RUNNER_SOURCED=1

# NOTICE: This list MUST be kept up-to-date. Any dependencies not
# present should be added ASAP as the library is updated.
declare -a _LIB_RUNNER_REQS=(
    jq
)
require "${_LIB_RUNNER_REQS[@]}" || exit $?
unset -a _LIB_RUNNER_REQS

# ----------------------- Runner helper functions ------------------------ #

# Takes a JSON payload over stdin and retrieves its contents using the
# filters in the given retrieval_filters associative array. The given
# retrieved associative array is populated with the results, with the
# processed field names as keys.
#
# Filters are not checked for correctness, but are assumed to have been
# validated before use here. Note that field keys in retrieval_filters
# are preemptively screened for uniqueness.
#
# Positional args:
#   $1  retrieval_filters   Associative array keyed by field name containing jq
#                           filters
#   $2  retrieved           Associative array keyed by field name to hold retrieved
#                           objects/data fields
retrieve_json_configs() {
    local -r retrieval_filters="${1:-}"
    local -r retrieved="${2:-}"
    local -i rc=0
    local err_msg

    # Test for missing/empty args
    [[ -z "${retrieval_filters}" ]] && {
        err_msg="${FUNCNAME[0]}: retrieval_filters associative array not given"
        ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[USAGE]))
    }
    [[ -z "${retrieved}" ]] && {
        err_msg="${FUNCNAME[0]}: retrieved associative array not given"
        ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[USAGE]))
    }

    # Test for invalid variable names
    if ! is_valid_varname "${retrieval_filters}"; then
        printf -v err_msg '%s: invalid variable name %q' \
            "${FUNCNAME[0]}" "${retrieval_filters}" ||
            err_msg=""
        [[ -z "${err_msg}" ]] &&
            err_msg="${FUNCNAME[0]}: invalid variable name given for 'retrieval_filters'"
        ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[USAGE]))
    fi
    if ! is_valid_varname "${retrieval_filters}"; then
        printf -v err_msg '%s: invalid variable name %q' \
            "${FUNCNAME[0]}" "${retrieved}" ||
            err_msg=""
        [[ -z "${err_msg}" ]] &&
            err_msg="${FUNCNAME[0]}: invalid variable name given for 'retrieved'"
        ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[USAGE]))
    fi

    # Verify that variables refer to associative arrays
    if ! names_array --is-set --readonly -- assoc "${retrieval_filters}"; then
        err_msg="${FUNCNAME[0]}: ${retrieval_filters} (retrieval_filters) is not an associative array, readonly, set or a combination of these"
        ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[USAGE]))
    fi
    if ! names_array -- assoc "${retrieved}"; then
        err_msg="${FUNCNAME[0]}: ${retrieved} (retrieved) is not an associative array"
        ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
    fi

    local -rn _retrieval_filters="${retrieval_filters}"
    local -rn _retrieved="${retrieved}"

    # Retrieve JSON payload over stdin
    local json_payload
    json_payload="$(<&1)" || {
        err_msg="${FUNCNAME[0]}: unable to retrieve JSON payload over stdin"
        ((DIE_ON_IOERR)) && die $((SYSEXITS[IOERR])) "${err_msg}"
        log FATAL "${err_msg}" || return $?
        return $((SYSEXITS[IOERR]))
    }

    # TODO: This is not going to work; screen for field name collisions instead
    # Preemptively screen for bad combinations of special 'object' and 'array' field name stand-ins
    local field_names key
    local -i key_object_seen=0
    local -i key_array_seen=0
    field_names="${!_retrieval_filters[*]}"
    readonly field_names
    for key in ${field_names}; do
        if [[ "${key}" == 'object' ]]; then
            if ((key_object_seen)); then
                err_msg="${FUNCNAME[0]}: multiple filters for 'object' found"
                ((DIE_ON_CONFIG)) && die $((SYSEXITS[DATAERR])) "${err_msg}"
                log ERROR "${err_msg}" || return $?
                return $((SYSEXITS[DATAERR]))
            elif ((key_array_seen)); then
                err_msg="${FUNCNAME[0]}: filters for both 'object' and 'array' found"
                ((DIE_ON_CONFIG)) && die $((SYSEXITS[DATAERR])) "${err_msg}"
                log ERROR "${err_msg}" || return $?
                return $((SYSEXITS[DATAERR]))
            fi
        elif [[ "${key}" == 'array' ]]; then
            if ((key_object_seen)); then
                err_msg="${FUNCNAME[0]}: filters for both 'object' and 'array' found"
                ((DIE_ON_CONFIG)) && die $((SYSEXITS[DATAERR])) "${err_msg}"
                log ERROR "${err_msg}" || return $?
                return $((SYSEXITS[DATAERR]))
            elif ((key_array_seen)); then
                err_msg="${FUNCNAME[0]}: multiple filters for 'array' found"
                ((DIE_ON_CONFIG)) && die $((SYSEXITS[DATAERR])) "${err_msg}"
                log ERROR "${err_msg}" || return $?
                return $((SYSEXITS[DATAERR]))
            fi
        fi
    done

    # Retrieve configs
    local config_name filter value
    local -a retrieved_batch=()
    for config_name in "${!_retrieval_filters[@]}"; do
        filter="${_retrieval_filters[${config_name}]}"
        value="$(timeout 5 jq -r "${filter}" <"${json_payload}" 2>/dev/null)" || rc=$?
        case "${rc}" in
        0)
            _retrieved["${config_name}"]="${value}"
            ;;
        1)
            log ERROR "error retrieving config field ${config_name} from ${json_payload}; aborting"
            return 1
            ;;
        2)
            log ERROR "${FUNCNAME[0]}: malformed filter (filter=${filter})"
            return $((SYSEXITS[CONFIG]))
            ;;
        124)
            die $((SYSEXITS[CONFIG])) "${FUNCNAME[0]}: FATAL: filter timed out (filter=${filter})"
            ;;
        *)
            die $((SYSEXITS[SOFTWARE])) "${FUNCNAME[0]}: FATAL: jq failed (rc=${rc})"
            ;;
        esac
    done
}
