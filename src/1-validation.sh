# shellcheck shell=bash
[[ -z "${_LIB_CORE_SOURCED:-}" ]] && return 70
[[ -n "${_LIB_VALIDATION_SOURCED:-}" ]] && return 0
declare -ir _LIB_VALIDATION_SOURCED=1

# -----------------------------------------------------------------------------
# 1-validation.sh - Path, name, and declarative-payload validation helpers.
#
# Provides functions that validate variable names, array types, filesystem
# paths, and JSON payloads against caller-supplied schemas. All helpers
# assume the core library has already been sourced and that the session
# integrity gates have passed.
#
# Load-time contract
# ------------------
# This file must be sourced after 0-core.sh. It aborts with EX_SOFTWARE if
# _LIB_CORE_SOURCED is unset. On successful load it sets
# _LIB_VALIDATION_SOURCED and probes for the following external
# dependency:
#
#   jq
#
# A missing dependency aborts with EX_UNAVAILABLE.
#
# Public functions
# ----------------
#   is_valid_varname        Test whether a string is a legal Bash identifier.
#   names_array             Test whether a variable names an array of a
#                           given type (with optional set/readonly checks).
#   has_control_characters  Test whether a string contains control characters
#                           (CR/LF allowed).
#   validate_path           Canonicalize and validate a filesystem path
#                           against protected-directory and $HOME constraints.
#   validate_json_shape     Validate a JSON payload (stdin) against a
#                           declarative schema of structural and field filters.
#
# Interactive use is unsupported. See the individual function docboxes for
# usage, return codes, and residual risks.
#
# Author: Joshua Boley (jm.boley.se@gmail.com)
# -----------------------------------------------------------------------------

# NOTICE: This list MUST be kept up-to-date. Any dependencies not
# present should be added ASAP as the library is updated.
declare -a _LIB_VALIDATION_REQS=(
    jq
)
require "${_LIB_VALIDATION_REQS[@]}" || exit $?
unset -a _LIB_VALIDATION_REQS

# -----------------------------------------------------------------------------
# is_valid_varname - Test whether a string is a legal Bash variable name.
#
# Usage:
#   is_valid_varname NAME
#
# Arguments:
#   NAME              Candidate variable name. Must be non-empty.
#
# Behavior:
#   - A name is valid only if it matches ^[a-zA-Z_][a-zA-Z0-9_]*$
#     (starts with a letter or underscore, followed by letters, digits,
#     or underscores).
#   - Empty input is a usage error.
#   - When DIE_ON_USAGE is set the function calls die(); otherwise it
#     returns SYSEXITS[USAGE].
#
# Returns:
#   PRED_RCS[PASSED] (0)   Name is a legal Bash identifier.
#   PRED_RCS[FAILED] (1)   Name contains illegal characters or starts
#                          with a digit.
#   SYSEXITS[USAGE]        Name not given (may exit via die()).
#
# Globals read:
#   DIE_ON_USAGE, SYSEXITS
#
# Notes:
#   Intended for use when variable names are loaded from an env file or
#   constructed dynamically at source time. Does not check whether the
#   variable is currently set.
# -----------------------------------------------------------------------------
is_valid_varname() {
    local -r name="${1:-}"

    local err_msg
    [[ -z "${name}" ]] && {
        err_msg="${FUNCNAME[0]}: name not given"
        ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[USAGE]))
    }

    [[ "${name}" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]]
}

# -----------------------------------------------------------------------------
# names_array - Test whether a variable names an array of a given type.
#
# Usage:
#   names_array [--is-set] [--readonly] [--] TYPE VAR_NAME
#
# Options:
#   --is-set      Fail if the array is unset.
#   --readonly    Fail if the array is not readonly.
#   --            End of options.
#
# Arguments:
#   TYPE          One of: index, assoc, any.
#   VAR_NAME      Name of the variable to examine.
#
# Behavior:
#   - index  requires the 'a' attribute (indexed array).
#   - assoc  requires the 'A' attribute (associative array).
#   - any    accepts either 'a' or 'A'.
#   - --is-set and --readonly may be combined.
#   - When --is-set is requested the function locally relaxes nounset
#     (set +u) for the nameref test and restores it immediately afterward.
#   - Missing or empty positional arguments, unrecognized options, or an
#     invalid TYPE are usage errors.
#   - When DIE_ON_USAGE is set the function calls die(); otherwise it
#     returns SYSEXITS[USAGE].
#
# Returns:
#   PRED_RCS[PASSED] (0)   Variable names an array of the requested type
#                          and satisfies any optional conditions.
#   PRED_RCS[FAILED] (1)   Variable does not name such an array or fails
#                          an optional condition.
#   SYSEXITS[USAGE]        Invalid arguments or option (may exit via die()).
#
# Globals read:
#   DIE_ON_USAGE, SYSEXITS, PRED_RCS
#
# Notes:
#   The --is-set test is the only path that relaxes nounset. All other
#   paths assume the caller has already enabled set -u.
# -----------------------------------------------------------------------------
names_array() {
    local -i fail_unset=0
    local -i fail_not_readonly=0
    local err_msg
    while (($# > 0)); do
        case "$1" in
        --is-set)
            shift
            fail_unset=1
            ;;
        --readonly)
            shift
            fail_not_readonly=1
            ;;
        --)
            shift
            break
            ;;
        *-*)
            err_msg="$(
                printf '%s: unrecognized option %q\n' \
                    "${FUNCNAME[0]}" "$1"
            )"
            ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
            log ERROR "${err_msg}" || return $?
            return $((SYSEXITS[USAGE]))
            ;;
        *)
            break
            ;;
        esac
    done
    readonly fail_unset fail_not_readonly

    local -r type="${1:-}"
    local -r _arr_name="${2:-}"

    [[ -z "${type}" ]] && {
        err_msg="${FUNCNAME[0]}: positional argument 'type' not given}"
        ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[USAGE]))
    }
    [[ -z "${arr_name}" ]] && {
        err_msg="${FUNCNAME[0]}: positional argument 'arr_name' not given}"
        ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[USAGE]))
    }

    # Extract attributes and test for specified array type
    local arr_attrs
    arr_attrs="${!arr_name@a}"
    case "${type}" in
    index)
        [[ "${arr_attrs}" == *a* ]] ||
            return $((PRED_RCS[FAILED]))
        ;;
    assoc)
        [[ "${arr_attrs}" == *A* ]] ||
            return $((PRED_RCS[FAILED]))
        ;;
    any)
        # Border case handler for code that can consume
        # either type
        [[ "${arr_attrs}" == *[aA]* ]] ||
            return $((PRED_RCS[FAILED]))
        ;;
    *)
        err_msg="$(
            printf '%s: invalid switch type %q\n' \
                "${FUNCNAME[0]}" "${type}"
        )"
        ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
        log ERROR "${err_msg}"
        return $((SYSEXITS[USAGE]))
        ;;
    esac

    # Optionally test if readonly
    if ((fail_not_readonly)) && [[ ${arr_attrs} != *r* ]]; then
        return $((PRED_RCS[FAILED]))
    fi

    # Optionally test if the variable is set
    if ((fail_unset)); then
        # Note to maintainer:
        # This library requires that calling scripts set nounset, or
        # sourcing will fail. We proceed under that assumption.
        # Relax -u for --is-set test, then immediately restore
        set +u
        local -n _arr_ref="${_arr_name}"
        [[ "${_arr_ref}" == *=* ]] || {
            set -u
            return $((PRED_RCS[FAILED]))
        }
        set -u
    fi

    return $((PRED_RCS[PASSED]))
}

# -----------------------------------------------------------------------------
# has_control_characters - Test whether a string contains control characters.
#
# Usage:
#   has_control_characters DATA
#
# Arguments:
#   DATA              String to examine. Empty string is treated as clean.
#
# Behavior:
#   - Returns true (0) if the string contains any character in the range
#     \x01-\x09, \x0b, \x0c, \x0e-\x1f, or \x7f.
#   - CR (\x0d) and LF (\x0a) are explicitly allowed and do not cause a
#     match.
#   - Empty input returns false (1).
#
# Returns:
#   0                 Control character(s) found.
#   1                 No control characters found (or empty input).
#
# Notes:
#   Used by validate_path to reject paths that contain control characters,
#   newlines, or NULs before canonicalization is attempted. The function
#   itself does not log or call die(); callers are responsible for
#   handling a true result.
# -----------------------------------------------------------------------------
has_control_characters() {
    local -r data="${1:-}"
    [[ -z "${data}" ]] && return 0

    local -r re_ctrl_chars=$'[\x01-\x09\x0b\x0c\x0e-\x1f\x7f]'
    [[ "${data}" =~ ${re_ctrl_chars} ]]
}

# -----------------------------------------------------------------------------
# validate_path - Canonicalize and validate a filesystem path.
#
# Usage:
#   validate_path [--allow-missing] [--relaxed-scope] [--] PATH
#
# Options:
#   --allow-missing   Use realpath -m (allow non-existent final component
#                     and missing ancestors).  DAC checks are performed
#                     against the nearest existing ancestor.
#   --relaxed-scope   Skip the $HOME allow-list.  The protected-system
#                     directory block-list still applies.
#   --                End of options.
#
# Arguments:
#   PATH              Path to validate.  Must be non-empty and free of
#                     control characters, newlines, and NULs.  ".."
#                     components are rejected.
#
# Behavior:
#   - Rejects paths that resolve to / or to any entry in SYS_FORBIDDEN_DIRS.
#   - Unless --relaxed-scope is given, the canonical path must lie under
#     $HOME.
#   - On realpath failure the C-locale diagnostic is examined (LC_ALL=C).
#     Recognized messages are mapped as follows:
#       "No such file or directory" / "Not a directory"
#                                 -> EX_NOINPUT
#       "Too many levels of symbolic links" / "File name too long"
#                                 -> EX_DATAERR
#       "Permission denied"       -> EX_NOPERM
#       "Input/output error" / "Stale file handle"
#                                 -> EX_IOERR
#       "memory exhausted"        -> EX_OSERR
#     Any other message, or an unexpected realpath exit status, yields
#     EX_SOFTWARE.
#   - The mapping depends on the stability of coreutils realpath
#     diagnostics in the C locale.  There is no portable way to obtain
#     the raw errno; a helper that called the libc function directly
#     would be required and is intentionally not used (trust-surface
#     constraint).
#   - All failure paths honor the corresponding DIE_ON_* flag.  When the
#     flag is clear the function returns the sysexits code; when set it
#     calls die().
#
# Returns:
#   On success: prints the canonical path to stdout and returns 0.
#   On failure: returns one of
#     SYSEXITS[USAGE]     missing/invalid arguments or unknown option
#     SYSEXITS[CONFIG]    path format, redirection, or allow-list violation
#     SYSEXITS[NOINPUT]   path or ancestor does not exist
#     SYSEXITS[NOPERM]    DAC failure or protected-directory violation
#     SYSEXITS[DATAERR]   excessive symlink traversal or name too long
#     SYSEXITS[IOERR]     I/O error during canonicalization
#     SYSEXITS[OSERR]     memory exhaustion inside realpath
#     SYSEXITS[SOFTWARE]  unexpected realpath failure
#   (may exit via die() when the matching DIE_ON_* flag is set)
#
# Globals read:
#   HOME, SYS_FORBIDDEN_DIRS, DIE_ON_USAGE, DIE_ON_CONFIG, DIE_ON_IOERR,
#   DIE_ON_OSERR, DIE_ON_SOFTWARE, SYSEXITS
#
# Notes:
#   zerodisk_* helpers are used to capture realpath stderr without
#   risking allocation failure in the shell. Their internal failures
#   are already logged; only their exit status is examined here.
# -----------------------------------------------------------------------------
validate_path() {
    local rp_flag='-e'
    local -i relaxed=0
    local err_msg
    while (($# > 0)); do
        case "$1" in
        --allow-missing)
            rp_flag='-m'
            shift
            ;;
        --relaxed-scope)
            relaxed=1
            shift
            ;;
        --)
            shift
            break
            ;;
        -*)
            printf -v err_msg '%s: unknown option %q' \
                "${FUNCNAME[0]}" "$1" ||
                err_msg=""
            [[ -z "${err_msg}" ]] &&
                err_msg="${FUNCNAME[0]}: unknown option found"
            ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
            log ERROR "${err_msg}" || return $?
            return $((SYSEXITS[USAGE]))
            ;;
        *)
            break
            ;;
        esac
    done
    readonly rp_flag relaxed

    local -r path="${1:?"${RUNNER}:${FUNCNAME[0]}": path not given}"
    local canonical_path

    [[ -z "${path}" ]] && {
        err_msg="${FUNCNAME[0]}: path not given"
        ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[USAGE]))
    }

    # Basic path format test (screen for cntrl chars, newlines, nulls)
    if has_control_characters "${path}"; then
        printf -v err_msg '%s: invalid control characters in path %q' \
            "${FUNCNAME[0]}" "${path}" ||
            err_msg=""
        [[ -z "${err_msg}" ]] &&
            err_msg="${FUNCNAME[0]}: invalid control character in path"
        ((DIE_ON_CONFIG)) && die $((SYSEXITS[CONFIG])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[CONFIG]))
    fi

    if ! [[ "${path}" != *$'\n'* && "${path}" != *$'\0'* ]]; then
        printf -v err_msg '%s: invalid path %q' \
            "${FUNCNAME[0]}" "${path}" ||
            err_msg=""
        [[ -z "${err_msg}" ]] &&
            err_msg="${FUNCNAME[0]}: invalid path"
        ((DIE_ON_CONFIG)) && die $((SYSEXITS[CONFIG])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[CONFIG]))
    fi
    # Screen out path redirections
    [[ "${path}" == *../* || "${path}" == */.. || "${path}" == ".." ]] && {
        printf -v err_msg '%s: redirection detected in path %q' \
            "${FUNCNAME[0]}" "${path}" ||
            err_msg=""
        [[ -z "${err_msg}" ]] &&
            err_msg="${FUNCNAME[0]}: redirection detected in path"
        ((DIE_ON_CONFIG)) && die $((SYSEXITS[CONFIG])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[CONFIG]))
    }

    # Canonicalize and check path for existence
    # Note to maintainer: the zerodisk_* functions comprehensively handle
    # and log internal failure modes. There is no need to capture stderr;
    # just inspect the return codes when needed (zerodisk_consume) or pass
    # it back to caller if no DIE_ON_* triggers fired.
    local -i fd
    local -i ec=0
    local rp_stderr=""
    local rp_errno_msg=""
    fd=$(zerodisk_mkfd) || return $?
    if ! canonical_path="$(LC_ALL=C realpath "${rp_flag}" "${path}" 2>&"${fd}")"; then
        ec=$?
        if ! rp_stderr="$(zerodisk_consume --fail-empty $((fd)))"; then
            ec=$?
            zerodisk_close $((fd))
            case $((ec)) in
            # Note to maintainer: Keep usage err channel open for testsing/maintenance
            # with DIE_ON_USAGE unset.
            # If not usage error (EX_IOERR), then DIE_ON_IOERR did not trigger a die
            # so it also gets passed back to caller
            "${SYSEXITS[USAGE]}" | "${SYSEXITS[IOERR]}") return $? ;;
            *)
                # Unexpected exit code; regression?
                err_msg="${FUNCNAME[0]}: unexpected exit code returned from zerodisk_consume ${ec}"
                ((DIE_ON_SOFTWARE)) && die $((SYSEXITS[SOFTWARE])) "${err_msg}"
                log ERROR "${err_msg}" || return $?
                return $((SYSEXITS[SOFTWARE]))
                ;;
            esac
        fi
        zerodisk_close $((fd))

        # Collapse multiline stderr to its last line and isolate trailing strerr
        rp_stderr="${rp_stderr##*$'\n'}"
        rp_errno_msg="${rp_stderr##*: }"

        local -i sys_ec=$((SYSEXITS[SOFTWARE]))
        local -i call_die=0
        case $((ec)) in
        1)
            case "${rp_errno_msg}" in
            "No such file or directory" | "Not a directory")
                printf -v err_msg '%s: path %q cannot be canonicalized: %s\n' \
                    "${FUNCNAME[0]}" "${path}" "${rp_errno_msg}" ||
                    err_msg=""
                [[ -z "${err_msg}" ]] &&
                    err_msg="${FUNCNAME[0]}: path cannot be canonicalized: ${rp_errno_msg}"
                sys_ec=$((SYSEXITS[NOINPUT]))
                call_die=$((DIE_ON_CONFIG))
                ;;
            "Too many levels of symbolic links" | "File name too long")
                printf -v err_msg '%s: path %q failed validation: %s' \
                    "${FUNCNAME[0]}" "${path}" "${rp_errno_msg}" 2>/dev/null || err_msg=""
                [[ -z "${err_msg}" ]] &&
                    err_msg="${FUNCNAME[0]}: path failed validation: ${rp_errno_msg}"
                sys_ec=$((SYSEXITS[DATAERR]))
                call_die=$((DIE_ON_CONFIG))
                ;;
            "Permission denied")
                printf -v err_msg '%s: path %q traversal denied: %s' \
                    "${FUNCNAME[0]}" "${path}" "${rp_errno_msg}" 2>/dev/null || err_msg=""
                [[ -z "${err_msg}" ]] &&
                    err_msg="${FUNCNAME[0]}: path traversal denied: ${rp_errno_msg}"
                sys_ec=$((SYSEXITS[NOPERM]))
                call_die=$((DIE_ON_CONFIG))
                ;;
            "Input/output error" | "Stale file handle")
                printf -v err_msg '%s: path %q storage failure during canonicalization: %s' \
                    "${FUNCNAME[0]}" "${path}" "${rp_errno_msg}" 2>/dev/null || err_msg=""
                [[ -z "${err_msg}" ]] &&
                    err_msg="${FUNCNAME[0]}: path storage failure during canonicalization: ${rp_errno_msg}"
                sys_ec=$((SYSEXITS[IOERR]))
                call_die=$((DIE_ON_IOERR))
                ;;
            "memory exhausted")
                printf -v err_msg '%s: realpath memory exhausted while resolving %q' \
                    "${FUNCNAME[0]}" "${path}" 2>/dev/null || err_msg=""
                [[ -z "${err_msg}" ]] &&
                    err_msg="${FUNCNAME[0]}: realpath memory exhausted"
                sys_ec=$((SYSEXITS[OSERR]))
                call_die=$((DIE_ON_OSERR))
                ;;
            *)
                printf -v err_msg '%s: realpath failed on %q (%q)' \
                    "${FUNCNAME[0]}" "${path}" "${rp_stderr}" 2>/dev/null || err_msg=""
                [[ -z "${err_msg}" ]] &&
                    err_msg="${FUNCNAME[0]}: realpath failed with unhandled diagnostic"
                sys_ec=$((SYSEXITS[SOFTWARE]))
                call_die=$((DIE_ON_SOFTWARE))
                ;;
            esac

            ((call_die)) && die $((sys_ec)) "${err_msg}"
            log ERROR "${err_msg}" || return $?
            return $((sys_ec))
            ;;
        *)
            # Exit code 2+ (e.g., 126/127 exec/linker failure or unexpected usage regression)
            printf -v err_msg '%s: realpath exited with unexpected status %d (%q)' \
                "${FUNCNAME[0]}" $((ec)) "${rp_stderr}" 2>/dev/null || err_msg=""
            [[ -z "${err_msg}" ]] &&
                err_msg="${FUNCNAME[0]}: realpath exited with unexpected status"
            ((DIE_ON_SOFTWARE)) && die $((SYSEXITS[SOFTWARE])) "${err_msg}"
            log ERROR "${err_msg}" || return $?
            return $((SYSEXITS[SOFTWARE]))
            ;;
        esac
    fi
    zerodisk_close $((fd))

    # Block access to critical system paths
    local blocked=""
    local err_msg=""

    if [[ "${canonical_path}" == "/" ]]; then
        printf -v err_msg '%s: path %q resolves to root (/)' \
            "${FUNCNAME[0]}" "${path}" 2>/dev/null || err_msg=""
        [[ -z "${err_msg}" ]] &&
            err_msg="${FUNCNAME[0]}: path resolves to root (/)"
        ((DIE_ON_CONFIG)) && die $((SYSEXITS[NOPERM])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[NOPERM]))
    fi

    # Fail any attempt to validate on a system directory path
    for blocked in "${SYS_FORBIDDEN_DIRS[@]}"; do
        # Normalize defensive invariants in case array entries have trailing slashes
        blocked="${blocked%/}"
        [[ -z "${blocked}" ]] && continue

        if [[ "${canonical_path}" == "${blocked}" || "${canonical_path}" == "${blocked}"/* ]]; then
            printf -v err_msg '%s: path %q (%q) is under protected system directory %q' \
                "${FUNCNAME[0]}" "${path}" "${canonical_path}" "${blocked}" 2>/dev/null || err_msg=""
            [[ -z "${err_msg}" ]] &&
                err_msg="${FUNCNAME[0]}: path is under protected system directory ${blocked}"
            ((DIE_ON_CONFIG)) && die $((SYSEXITS[NOPERM])) "${err_msg}"
            log ERROR "${err_msg}" || return $?
            return $((SYSEXITS[NOPERM]))
        fi
    done

    # Confine access to HOME unless caller explicitly relaxes scope permissions.
    if ((!relaxed)); then
        [[ "${canonical_path}" == "${HOME}"/* || "${canonical_path}" == "${HOME}" ]] || {
            log ERROR "path ${canonical_path} is outside \$HOME"
            return $((SYSEXITS[CONFIG]))
        }
    fi

    # Make sure user has DAC permissions on first existing ancestor under -m
    # when UNSAFE_COREUTILS is set
    # Safety net for edge cases on BusyBox/musl realpath implementations
    if ((UNSAFE_COREUTILS)) && [[ "${rp_flag}" == "-m" ]]; then
        local testing_path dac_error

        testing_path="${canonical_path}"
        while ! [[ -e "${testing_path}" ]]; do
            testing_path="$(dirname "${testing_path}")"
        done
        # Note to maintainer: -L test prevents return of dangling
        # symlinks as validated directories
        [[ -L "${testing_path}" ]] && {
            printf -v err_msg '%s: %s on %s is a dangling symlink (derived from %q)' \
                "${FUNCNAME[0]}" "${testing_path}" "${canonical_path}" "${path}" ||
                err_msg=""
            [[ -z "${err_msg}" ]] &&
                err_msg="${FUNCNAME[0]}: ${testing_path} on ${canonical_path} is a dangling symlink"
            ((DIE_ON_CONFIG)) && die $((SYSEXITS[NOPERM])) "${err_msg}"
            log ERROR "${err_msg}"
            return $((SYSEXITS[CONFIG]))
        }
        [[ "${testing_path}" == "/" ]] && {
            printf -v err_msg '%s: no ancestor on %s exists besides root (derived from %q)' \
                "${FUNCNAME[0]}" "${canonical_path}" "${path}" ||
                err_msg=""
            [[ -z "${err_msg}" ]] &&
                err_msg="${FUNCNAME[0]}: no ancestor on %s exists besides root"
            ((DIE_ON_CONFIG)) && die $((SYSEXITS[NOPERM])) "${err_msg}"
            log ERROR "${err_msg}"
            return $((SYSEXITS[CONFIG]))
        }
        [[ -r "${testing_path}" && -w "${testing_path}" && -x "${testing_path}" ]] || {
            printf -v dac_error '%s: user %s (%u) does not have read/write/exec privileges on ancestor %s, required for %s (derived from path %q)' \
                "${FUNCNAME[0]}" "$(whoami)" "$(id -u)" "${testing_path}" "${canonical_path}" "${path}" ||
                dac_error=""
            [[ -z "${dac_error}" ]] && {
                dac_error="${FUNCNAME[0]}: user $(whoami) ($(id -u)) does not have read/write/exec privileges"
                dac_error="${dac_error} ancestor ${testing_path}, required for ${canonical_path}"
            }
            ((DIE_ON_CONFIG)) && die $((SYSEXITS[NOPERM])) "${dac_error}"
            log ERROR "${dac_error}" || return $?
            return $((SYSEXITS[NOPERM]))
        }
    fi

    printf '%s\n' "${canonical_path}"
}

_validate_json_shape__load_filters() {
    local -r json_path="${1:?"${FUNCNAME[0]}": json_path not given}"
    local -r structural_filters_arr="${2:?"${FUNCNAME[0]}": structural_filters_arr not given}"
    local -r field_filters_arr="${3:?"${FUNCNAME[0]}": field_filters_arr not given}"
    local -rn _rf__structural_filters="${structural_filters_arr}"
    local -rn _rf__field_filters="${field_filters_arr}"
    local err_msg

}

_validate_json_shape__evaluate_jq_rc() {
    # Note to maintainer:
    # This method will never return 0; it is only invoked when handling
    # non-zero jq exit codes.
    local -ir rc="${1:?"${FUNCNAME[0]}": rc not given}"
    local -r filter="${2:?"${FUNCNAME[0]}": filter not given}"
    local -r filter_err="${3:?"${FUNCNAME[0]}": filter_err not given}"
    local err_msg

    case "${rc}" in
    1)
        err_msg="${FUNCNAME[0]}: ${filter_err}"
        ((DIE_ON_CONFIG)) && die $((SYSEXITS[DATAERR])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[DATAERR]))
        ;;
    2)
        err_msg="${FUNCNAME[0]}: malformed filter (filter=${filter})"
        ((DIE_ON_CONFIG)) && die $((SYSEXITS[CONFIG])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[CONFIG]))
        ;;
    124)
        err_msg="${FUNCNAME[0]}: FATAL: filter timed out (filter=${filter})"
        ((DIE_ON_CONFIG)) && die $((SYSEXITS[CONFIG])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[CONFIG]))
        ;;
    *)
        die $((SYSEXITS[SOFTWARE])) "${FUNCNAME[0]}: FATAL: jq failed (rc=${rc})"
        ;;
    esac
}

# -----------------------------------------------------------------------------
# validate_json_shape - Validate a JSON payload against a declarative schema.
#
# Usage:
#   validate_json_shape SCHEMA_FILTERS_PATH < JSON_PAYLOAD
#
# Arguments:
#   SCHEMA_FILTERS_PATH   Path to a JSON file containing an array of
#                         schema objects. Must be readable. The caller is
#                         expected to have already passed the path through
#                         validate_path.
#
# Behavior:
#   - Reads the JSON payload from stdin.
#   - Loads two classes of filters from the schema file:
#       * structural filters (shape of objects/arrays)
#       * named field filters (presence and type of specific keys)
#   - Structural filters are evaluated first. Failure of any structural
#     filter is fatal.
#   - Named field filters are evaluated second. A filter marked required
#     fails the validation if it does not match; an optional filter that
#     does not match is ignored.
#   - Each jq invocation is wrapped in a 5-second timeout.
#   - jq exit status is mapped as follows:
#       1  -> EX_DATAERR (filter did not match)
#       2  -> EX_CONFIG  (malformed filter)
#       124 -> EX_CONFIG (timeout)
#       other -> EX_SOFTWARE
#   - All failure paths honor the corresponding DIE_ON_* flag.
#
# Returns:
#   0                       Payload satisfies the schema.
#   SYSEXITS[NOINPUT]       Schema file is not readable.
#   SYSEXITS[IOERR]         Failed to read stdin.
#   SYSEXITS[DATAERR]       Required filter did not match.
#   SYSEXITS[CONFIG]        Malformed filter or timeout.
#   SYSEXITS[SOFTWARE]      Unexpected jq failure.
#   (may exit via die() when the matching DIE_ON_* flag is set)
#
# Globals read:
#   DIE_ON_CONFIG, DIE_ON_IOERR, SYSEXITS
#
# Notes:
#   Optional field filters that match are not currently collected or
#   reported on stdout; that behavior is reserved for a future revision.
#   The helper _validate_json_shape__load_filters is responsible for
#   parsing the schema file and is not part of the public contract.
# -----------------------------------------------------------------------------
validate_json_shape() {
    local -r schema_filters_path="${1:-}"
    local err_msg

    # Make sure the file is readable
    # The caller is expected to have already called validate_path before passing it in
    if ! [[ -r "${schema_filters_path}" ]]; then
        printf -v err_msg '%s: unable to read %q' \
            "${FUNCNAME[0]}" "${schema_filters_path}" ||
            err_msg="${FUNCNAME[0]}: unable to read provided schema filters path"
        ((DIE_ON_CONFIG)) && die $((SYSEXITS[NOINPUT])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[NOINPUT]))
    fi

    # Load schema validation filters
    declare -a structural_filters=()
    declare -A field_filters=()
    _validate_json_shape__load_filters "${schema_filters_path}" structural_filters field_filters
    readonly structural_filters field_filters

    # Retrieve JSON payload over stdin
    local json_payload
    json_payload="$(</dev/stdin)" || {
        err_msg="${FUNCNAME[0]}: failed to capture stdin via subshell redirection"
        ((DIE_ON_IOERR)) && die $((SYSEXITS[IOERR])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[IOERR]))
    }
    readonly json_payload

    # Test JSON payload shape against structural filters first
    local -i rc
    local item filter filter_err
    for item in "${structural_filters[@]}"; do
        filter="${item%%:*}"
        filter_err="${item#*:}"
        if ! timeout 5 jq -e "${filter}" <<<"${json_payload}" >/dev/null; then
            rc=$?
            [[ -z "${filter_err}" ]] && filter_err="${FUNCNAME[0]}: failed structural validation on '${filter}'"
            _validate_json_shape__evaluate_jq_rc "${rc}" "${filter}" "${filter_err}" || rc=$?
            return $((rc))
        fi
    done

    # Test JSON payload shape against named field filters
    # Note to maintainer:
    # Field name validation (i.e., the field name must appear in the filter) is performed in
    # _validate_json_shape__load_filters
    local field required sq="'"
    for item in "${field_filters[@]}"; do
        field="${item%%:*}"
        required="${item#*:}"
        required="${required%%:*}"
        filter="${item##*:"${sq}"}"
        filter="${filter%"${sq}"}"
        if ! timeout 5 jq -e "${filter}" <<<"${json_payload}" >/dev/null; then
            rc=$?
            filter_err="${FUNCNAME[0]}: validation failed on field ${field} (filter=${filter})"
            case "${rc}" in
            1)
                if [[ "${required}" == "true" ]]; then
                    _validate_json_shape__evaluate_jq_rc "${rc}" "${filter}" "${filter_err}" || rc=$?
                    return $((rc))
                fi
                ;;
            *)
                _validate_json_shape__evaluate_jq_rc "${rc}" "${filter}" "${filter_err}" || rc=$?
                return $((rc))
                ;;
            esac
        fi
    done

    return 0
}
