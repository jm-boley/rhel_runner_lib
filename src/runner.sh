# shellcheck shell=bash
[[ -z "${_LIB_CORE_SOURCED:-}" ]] && return 70
[[ -n "${_LIB_RUNNER_SOURCED:-}" ]] && return 0
declare -ir _LIB_RUNNER_SOURCED=1

# -----------------------------------------------------------------------------
# runner.sh - Runner scaffolding helpers.
#
# Provides functions that extract structured data from JSON payloads for
# use by project-specific runners. All helpers assume the core library
# has already been sourced and that the session integrity gates have passed.
#
# Load-time contract
# ------------------
# This file must be sourced after 0-core.sh. It aborts with EX_SOFTWARE if
# _LIB_CORE_SOURCED is unset. On successful load it sets
# _LIB_RUNNER_SOURCED and probes for the following external
# dependency:
#
#   jq
#
# A missing dependency aborts with EX_UNAVAILABLE.
#
# Public functions
# ----------------
#   retrieve_json_configs   Extract fields from a JSON payload (stdin)
#                           using caller-supplied jq filters and store
#                           the results in a caller-provided associative
#                           array.
#
# Interactive use is unsupported. See the individual function docboxes for
# usage, return codes, and residual risks.
#
# Author: Joshua Boley (jm.boley.se@gmail.com)
# -----------------------------------------------------------------------------

# NOTICE: This list MUST be kept up-to-date. Any dependencies not
# present should be added ASAP as the library is updated.
declare -a _LIB_RUNNER_REQS=(
    jq
)
require "${_LIB_RUNNER_REQS[@]}" || exit $?
unset -a _LIB_RUNNER_REQS

# ----------------------- Runner helper functions ------------------------ #

# -----------------------------------------------------------------------------
# retrieve_json_configs - Extract fields from a JSON payload using caller filters.
#
# Usage:
#   retrieve_json_configs RETRIEVAL_FILTERS RETRIEVED < JSON_PAYLOAD
#
# Arguments:
#   RETRIEVAL_FILTERS   Name of a readonly associative array whose keys are
#                       field names and whose values are jq filters.
#   RETRIEVED           Name of an associative array that will be populated
#                       with the extracted values (keyed by field name).
#
# Behavior:
#   - Both arguments must be legal Bash variable names that refer to
#     associative arrays. RETRIEVAL_FILTERS must also be set and readonly.
#   - The JSON payload is read from stdin.
#   - Filters are not validated for syntactic correctness; the caller is
#     expected to have verified them beforehand.
#   - Special stand-in keys "object" and "array" are screened for
#     uniqueness and mutual exclusion. Multiple occurrences of either, or
#     the presence of both, is a data error.
#   - Each filter is applied to the payload; successful results are stored
#     in the RETRIEVED array under the corresponding field name.
#   - All failure paths honor the corresponding DIE_ON_* flag.
#
# Returns:
#   0                       Extraction completed.
#   SYSEXITS[USAGE]         Missing arguments, illegal variable names, or
#                           arguments that do not name associative arrays.
#   SYSEXITS[IOERR]         Failed to read stdin.
#   SYSEXITS[DATAERR]       Conflicting or duplicate stand-in keys.
#   (may exit via die() when the matching DIE_ON_* flag is set)
#
# Globals read:
#   DIE_ON_USAGE, DIE_ON_IOERR, DIE_ON_CONFIG, SYSEXITS
#
# Notes:
#   The function does not clear the RETRIEVED array before writing. Callers
#   that need a clean result should unset or redeclare it first.
# -----------------------------------------------------------------------------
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
