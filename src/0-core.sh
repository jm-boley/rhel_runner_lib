# shellcheck shell=bash
[[ -n "${_LIB_CORE_SOURCED:-}" ]] && return 0
declare -ir _LIB_CORE_SOURCED=1

# -----------------------------------------------------------------------------
# 0-core.sh - Core library implementation provider.
#
# Provides the foundational primitives used by non-interactive runners:
# logging, termination, path validation, dependency checking, zero-disk
# temporary file descriptors, and the load-time session integrity gates.
#
# Load-time contract
# ------------------
# This file must be sourced first. It sets _LIB_CORE_SOURCED and then
# performs the following checks before any function definitions are
# executed. Failure of any check exits immediately with a documented
# sysexits.h code:
#
#   - Privilege gate (EUID / id -u / SUDO_*). Root is rejected
#     (EX_NOPERM). (NIST AC-6; DISA SRG-OS least-privilege rules)
#   - Session integrity. Required environment variables must be present
#     and non-empty. At minimum the library requires HOME, PATH, and TERM;
#     additional variables may be checked by the source. A missing or
#     empty variable is treated as a degraded TTY and aborts with
#     EX_SOFTWARE. (NIST AU-2, CM-6, SI-7)
#   - Shell-option contract (set -u and set -o pipefail already enabled).
#     (NIST CM-6, SI-11)
#   - POSIX / bash built-ins probe. A minimal bash that has omitted
#     required built-ins is rejected. (NIST CM-6, SI-7)
#   - External utilities probe via require() (realpath, mktemp, timeout,
#     whoami, grep, dirname). Missing utility aborts with EX_UNAVAILABLE.
#     (NIST AU-2, CM-6)
#   - Coreutils flavor probe. Sets the readonly flag NONGLIBC_COREUTILS
#     when a non-GNU implementation is detected.
#     (NIST CM-6, SI-7; residual risk explicitly documented)
#
# Termination policy
# ------------------
# DIE_ON_* flags (DIE_ON_USAGE, DIE_ON_CONFIG, DIE_ON_IOERR,
# DIE_ON_UNAVAILABLE, DIE_ON_OSERR, DIE_ON_OSFILE, DIE_ON_SOFTWARE)
# default to enabled. Detailed documentation of exit policy controls
# is provided in README.md. When a flag is set, the corresponding error
# class calls die(); when clear, the function returns the matching
# SYSEXITS code. log() and log_multiline() never exit. Only die() or an
# explicit exit after a DIE_ON_* test may terminate the process.
# (NIST AU-5, SI-11)
#
# Public globals
# --------------
# Callers may set the following before or immediately after sourcing to
# control logging behavior:
#
#   LOG_LVL   Minimum severity that will be emitted (default INFO).
#             Recognized values: DEBUG, INFO, WARN, ERROR, FATAL.
#   LOG_FD    File descriptor to which log lines are written (default 2).
#
# Exit codes
# ----------
# All error paths use sysexits.h codes in the range 64–78 (exposed as
# EX_* symbols). The complete mapping is documented in README.md.
# Predicate helpers use a separate contract (PRED_RCS: 0/1/3).
#
# Subsequent library files must test for _LIB_CORE_SOURCED and abort if
# it is unset. Interactive use and PTY sessions are unsupported.
# (NIST CM-6, AU-12)
#
# Author: Joshua Boley (jm.boley.se@gmail.com)
# -----------------------------------------------------------------------------

declare _fatal_diag_template
_fatal_diag_template="${BASH_SOURCE[0]##*/}: FATAL: degraded TTY session; %s failed during session integrity diagnostics"
readonly _fatal_diag_template

# Note to maintainer:
# echo() fallbacks must be used throughout library code as best-effort
# attempts to maintain reporting in incrementally-degraded sessions.
#
# Require printf
printf --version &>/dev/null || {
    echo "${_fatal_diag_template/"%s"/"printf"}" || true
    exit 70 # EX_SOFTWARE
}

# Refuse to run as root
if ((EUID == 0)) || [[ "$(id -u 2>/dev/null)" == 0 ]] ||
    [[ -n "${SUDO_UID:-}${SUDO_USER:-}" ]]; then
    printf '%s: FATAL: library must not be sourced by root\n' \
        "${BASH_SOURCE[0]##*/}" >&2 ||
        echo "${BASH_SOURCE[0]##*/}: FATAL: library must not be sourced by root" ||
        true
    exit 77 # EX_NOPERM
fi

# Prevent callers from unsetting required globals; fail immediately if
# nounset is absent
[[ $- == *u* ]] || {
    printf '%s: FATAL: library requires nounset (set -u)\n' \
        "${BASH_SOURCE[0]##*/}" >&2 ||
        echo "${BASH_SOURCE[0]##*/}: FATAL: library requires nounset (set -u)" ||
        true
    exit 70 # EX_SOFTWARE
}
set -o pipefail

# Probe for non-standard coreutils implementation (e.g.,
# BusyBox/musl on Alpine) and set warning flag accordingly
#
# Note to maintainer:
# Enables extra safety nets for edge cases that tend to surface
# in the musl library, specifically. No guarantee that library
# functions will be well-behaved on any other non-glibc coreutils
# implementation is attempted.
#
# NOTICE: All library functions that depend on coreutils must be
# thoroughly reviewed for non-glibc linkage edge cases.

declare -i NONGLIBC_COREUTILS
declare LINKED_LIB
declare _env_diagnostic
LINKED_LIB="$(ldd --version 2>&1)" || {
    NONGLIBC_COREUTILS=1
    printf '%s: non-glibc library; best-effort mitigations enabled\n' \
        "${BASH_SOURCE[0]##*/}" >&2 ||
        echo "${BASH_SOURCE[0]##*/}: non-glibc library detected; best-effort mitigations enabled" >&2 ||
        true
}
# shellcheck disable=SC2034
readonly NONGLIBC_COREUTILS LINKED_LIB

# Diagnose and report edge cases where coreutils report
# 'GNU coreutils' but link against a non-glibc library (e.g.,
# some Alpine configurations)
_env_diagnostic="$(realpath --version 2>/dev/null)" || {
    printf "%s\n' ${_fatal_diag_template/"%s"/"realpath"}" >&2 ||
        echo "${BASH_SOURCE[0]##*/}: ${_fatal_diag_template/"%s"/"realpath"}" >&2 ||
        true
    return 70 # EX_SOFTWARE
}
if ((NONGLIBC_COREUTILS)) && [[ "${_env_diagnostic}" == *'GNU coreutils'* ]]; then
    printf '%s: WARN: coreutils reports GNU but link against a non-glibc library\n' \
        "${BASH_SOURCE[0]##*/}" >&2 ||
        echo "${BASH_SOURCE[0]##*/}: WARN: coreutils reports GNU but link against a non-glibc library" >&2 ||
        true
fi
unset _env_diagnostic _fatal_diag_template

# shellcheck disable=SC2034
declare -r LIB_ORCH_CICD_VERSION="0.1.2"

# sysexits.h compliant audit exit/return codes
declare -iA SYSEXITS=(
    [SUCCESS]=0      # Completed w/o errors
    [USAGE]=64       # API usage violation
    [DATAERR]=65     # User data format errors
    [NOINPUT]=66     # Input file missing or unreadable
    [UNAVAILABLE]=69 # System resource/dependency missing
    [SOFTWARE]=70    # Internal logic error
    [OSERR]=71       # System/OS operations failure (pipes, fork)
    [CANTCREAT]=73   # Unable to create user requested file
    [IOERR]=74       # I/O error during file operation
    [NOPERM]=77      # User process lacks permissions (DAC)
    [CONFIG]=78      # Invalid configuration or argumentation
)
# shellcheck disable=SC2034
readonly SYSEXITS

# Predicate return status codes
declare -iA PRED_RCS=(
    [PASSED]=0      # Pass/true
    [FAILED]=1      # Fail/false
    [EXT_FAILURE]=2 # Inconclusive (e.g., dependency failure)
)
# shellcheck disable=SC2034
readonly PRED_RCS

# Logging
readonly LOG_LVL=${LOG_LVL:-INFO}
if ! [[ "${LOG_LVL}" =~ ^(DEBUG|INFO|WARN|ERROR)$ ]]; then
    printf 'illegal LOG_LVL value %q\n' "${LOG_LVL}" >&2
    exit $((SYSEXITS[CONFIG]))
fi
declare _LOG_FD=${LOG_FD:-2}
if ! [[ "${_LOG_FD}" =~ ^[1-9][0-9]*$ ]] || ! { true >&"${_LOG_FD}"; } 2>/dev/null; then
    printf 'illegal or closed LOG_FD %q\n' "${_LOG_FD}" >&2
    exit $((SYSEXITS[CONFIG]))
fi
declare -ir LOG_FD=$((_LOG_FD))
unset _LOG_FD
declare -A _LOG_RANKS=(
    [DEBUG]=0
    [INFO]=1
    [WARN]=2
    [ERROR]=3
    [FATAL]=4
)
readonly _LOG_RANKS

# Agent die usage toggles
declare -ir DIE_ON_USAGE="${DIE_ON_USAGE:-1}"
declare -ir DIE_ON_CONFIG="${DIE_ON_CONFIG:-1}"
declare -ir DIE_ON_SOFTWARE="${DIE_ON_SOFTWARE:-1}"
declare -ir DIE_ON_IOERR="${DIE_ON_IOERR:-1}"
declare -ir DIE_ON_UNAVAILABLE="${DIE_ON_UNAVAILABLE:-1}"
declare -ir DIE_ON_OSERR="${DIE_ON_OSERR:-1}"
declare -ir DIE_ON_OSFILE="${DIE_ON_OSFILE:-1}"

# Blocked system directories
declare -a SYS_FORBIDDEN_DIRS=(
    /bin /sbin /usr /lib /lib64 /boot /etc /dev /proc /sys /run
    /root /var/log /var/lib /var/cache /opt /srv /tmp /var/tmp /lost+found
)
# shellcheck disable=SC2034
readonly SYS_FORBIDDEN_DIRS

# -----------------------------------------------------------------------------
# require - Verify that required external commands are present.
#
# Usage:
#   require [--allow-empty] [--] COMMAND...
#
# Options:
#   --allow-empty   Zero positional arguments is a successful no-op
#                   (returns EX_SUCCESS).  Default is to treat zero
#                   arguments as a usage error (EX_USAGE).
#   --              End of options.
#
# Arguments:
#   COMMAND         One or more command names.  Each name must match
#                   ^[a-zA-Z][a-zA-Z0-9._-]+$ ; others are rejected as
#                   EX_DATAERR.  There is no override.
#
# Behavior:
#   - Pure presence test via `command -v`.  Does not execute the
#     commands or verify version/feature compatibility.  Functional
#     edge cases are handled by NONGLIBC_COREUTILS safety nets or by
#     later call-site failures.
#   - First checks that the POSIX `command` builtin (via `echo`) is
#     usable.  A failure is logged at FATAL.  Termination is controlled
#     solely by DIE_ON_SOFTWARE.
#   - Remaining arguments are checked with `command -v`.  Any missing
#     commands are collected and reported.  The log level is ERROR
#     unless DIE_ON_UNAVAILABLE is set, in which case die() is invoked.
#   - Severity (FATAL vs ERROR) describes the condition; the DIE_ON_*
#     flags alone decide whether the process terminates.
#   - Untrusted input is screened for illegal characters before any
#     lookup (Bash 4.4 empty-array expansion is also avoided by the
#     zero-argument guard).
#
# Returns:
#   SYSEXITS[SUCCESS] (0)   all commands resolved, or --allow-empty
#                           with zero arguments
#   SYSEXITS[USAGE]         zero arguments without --allow-empty, or
#                           unrecognized option
#   SYSEXITS[DATAERR]       illegal dependency name
#   SYSEXITS[UNAVAILABLE]   one or more commands missing (or builtin
#                           unusable) and the corresponding DIE_ON_*
#                           flag is off
#   (may exit)              via die() when a DIE_ON_* flag forces exit
#   (may return)            the status from log() if logging itself
#                           fails and DIE_ON_IOERR is off
#
# Globals read:
#   DIE_ON_USAGE, DIE_ON_CONFIG, DIE_ON_SOFTWARE, DIE_ON_UNAVAILABLE,
#   DIE_ON_IOERR, SYSEXITS
# -----------------------------------------------------------------------------
require() {
    local -i strict=1
    local err_msg
    while (($# > 0)); do
        case "$1" in
        --allow-empty)
            strict=0
            shift
            ;;
        --)
            shift
            break
            ;;
        -*)
            printf -v err_msg '%s: unrecognized option %q' \
                "${FUNCNAME[0]}" "$1" ||
                err_msg="${FUNCNAME[0]}: unrecognized option given"
            ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
            log ERROR "${err_msg}" || return $?
            return $((SYSEXITS[USAGE]))
            ;;
        *) break ;;
        esac
    done
    readonly strict

    # Reject no positional arguments unless --allow-empty was passed
    if (($# == 0)); then
        ((!strict)) && return $((SYSEXITS[SUCCESS]))
        err_msg="${FUNCNAME[0]}: no positional arguments given"
        ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[USAGE]))
    fi

    # Individually screen dependencies as they are added; reject
    # illegal external binary names.
    # Note to maintainer:
    # Should be sufficient to catch control chars, most
    # injections, and other malformed external input. Non-standard
    # dependency names should be rejected as unsafe. There is no
    # override.
    local -a dependencies=()
    while (($# > 0)); do
        [[ "$1" =~ ^[a-zA-Z][a-zA-Z0-9._-]+$ ]] || {
            printf -v err_msg '%s: invalid dependency name found in user input %q' \
                "${FUNCNAME[0]}" "$1" ||
                err_msg="${FUNCNAME[0]}: invalid dependency name found in user input"
            ((DIE_ON_CONFIG)) && die $((SYSEXITS[DATAERR])) "${err_msg}"
            log ERROR "${err_msg}" || return $?
            return $((SYSEXITS[DATAERR]))
        }
        dependencies+=("$1")
        shift
    done
    readonly dependencies

    # Screen for broken/degraded command -v
    local -a cmd=()
    local msg="POSIX built-in 'command -v' unavailable or degraded;"
    if ! command -v echo &>/dev/null; then
        if ((DIE_ON_SOFTWARE)); then
            msg="${msg} terminating ..."
            cmd=(die $((SYSEXITS[SOFTWARE])) "${msg}")
        else
            msg="${msg} aborting ${FUNCNAME[0]} checks"
            cmd=(log FATAL "${msg}")
        fi
        "${cmd[@]}" || return $?
    fi

    # Verify presence of required dependencies
    local tool_name
    local -a missing=()
    for tool_name in "${dependencies[@]}"; do
        if ! command -v "${tool_name}" &>/dev/null; then
            missing+=("${tool_name}")
        fi
    done

    # Report any missing dependencies and return (or exit)
    if ((${#missing[@]} > 0)); then
        msg="missing dependencies found: ${missing[*]}"
        if ((DIE_ON_UNAVAILABLE)); then
            msg="${msg}; terminating ..."
            cmd=(die $((SYSEXITS[UNAVAILABLE])) "${msg}")
        else
            cmd=(log ERROR "${msg}")
        fi
        "${cmd[@]}" || return $?
        return $((SYSEXITS[UNAVAILABLE]))
    fi
    return $((SYSEXITS[SUCCESS]))
}

# Fail immediately if required POSIX / bash built-ins are missing or
# non-functional (ultra-minimal or "pure POSIX" bash builds).
#
# Note to maintainer:
# Separate from the external-utility check so a missing builtin is
# reported distinctly. command -v works for both special builtins and
# the [[ compound command.
declare -a _LIB_ORCH_CICD_BUILTINS=(
    command type printf read mapfile local
)
require "${_LIB_ORCH_CICD_BUILTINS[@]}" || exit $?
# [[ is a compound command; test it directly
if ! [[ -n "${BASH_VERSION:-}" ]]; then
    printf '%s: FATAL: [[ compound command unavailable\n' \
        "${BASH_SOURCE[0]##*/}" >&2 ||
        echo "${BASH_SOURCE[0]##*/}: FATAL: [[ compound command unavailable" ||
        true
    exit 70 # EX_SOFTWARE
fi
unset -a _LIB_ORCH_CICD_BUILTINS

# Fail immediately if any known required coreutils are not present
# in the environment.
#
# Note to maintainer:
# Catches compatibility edge cases with minimalistic coreutils
# packages, such as those deployed on some of the Debian-based
# minimal container images.
#
# NOTICE: This list MUST be kept up-to-date. Any dependencies not
# present should be added ASAP as the library is updated.
declare -a _LIB_ORCH_CICD_REQS=(
    realpath mktemp timeout whoami grep dirname
)
require "${_LIB_ORCH_CICD_REQS[@]}" || exit $?
unset -a _LIB_ORCH_CICD_REQS

# -----------------------------------------------------------------------------
# _log__send - Internal helper that performs the actual log write.
#
# Writes a pre-formatted line to the given file descriptor.  On failure
# falls back to stderr and finally to echo.  Contains a re-entrancy guard.
# Not for direct use; call log() or log_multiline() instead.
#
# Usage (internal):
#   _log__send LEVEL MSG FD
#
# Returns:
#   SYSEXITS[SUCCESS]  write succeeded
#   SYSEXITS[IOERR]    all write attempts failed
#   SYSEXITS[SOFTWARE] re-entrant call rejected
# -----------------------------------------------------------------------------
_log__send() {
    # Re-entrancy guard
    ((${_LOG_IN_PROGRESS:-0})) && return $((SYSEXITS[SOFTWARE]))
    local -i _LOG_IN_PROGRESS=1

    local -r level="${1:?"${FUNCNAME[0]}": level not given}"
    local -r msg="${2:?"${FUNCNAME[0]}": msg not given}"
    local -ir fd="${3:?"${FUNCNAME[0]}": fd not given}"
    local -r agent="${BASH_SOURCE[0]##*/}"
    local ts

    printf -v ts '%(%Y-%m-%dT%H:%M:%S%z)T' -1 || ts="unknown-time"
    if ! printf '[%s] %s[%d]: %s: %s\n' \
        "${ts}" "${agent}" "$$" "${level}" "${msg}" >&"${fd}"; then
        printf '[%s] %s[%d]: %s: %s\n' \
            "${ts}" "${agent}" "$$" "${level}" "${msg}" >&2 ||
            echo "${ts} ${agent} $$ ${level} ${msg}" >&2 || true
        return $((SYSEXITS[IOERR]))
    fi
    return $((SYSEXITS[SUCCESS]))
}

# -----------------------------------------------------------------------------
# log - Emit a ranked, timestamped log message.
#
# Usage:
#   log LEVEL MESSAGE...
#
# Arguments:
#   LEVEL     One of DEBUG, INFO, WARN, WARNING, ERROR, ERR, FATAL,
#             CRIT, CRITICAL (case-insensitive).  Unrecognized values
#             are a usage error.
#   MESSAGE   One or more words that are joined and logged.  Must be
#             non-empty.
#
# Behavior:
#   - Messages below LOG_LVL are discarded.
#   - The write is performed by _log__send.  On primary-fd failure the
#     message is retried on stderr (and finally via echo).
#   - Usage errors honor DIE_ON_USAGE; I/O errors from the sender honor
#     DIE_ON_IOERR.
#
# Returns:
#   SYSEXITS[SUCCESS] (0)  message accepted (or filtered)
#   SYSEXITS[USAGE]        missing/invalid arguments (unless DIE_ON_USAGE)
#   (may exit)             on FATAL or when a DIE_ON_* flag forces exit
#
# Globals read:
#   LOG_LVL, LOG_FD, _LOG_RANKS, DIE_ON_USAGE, DIE_ON_IOERR, SYSEXITS
#
# Notes:
#   Internal helper _log__send uses ${var:?} so argument errors abort
#   immediately during testing.  A re-entrancy guard inside _log__send
#   prevents recursive logging.
# -----------------------------------------------------------------------------
log() {
    if [[ "$#" -eq 0 ]]; then
        _log__send ERROR "${FUNCNAME[0]}: positional arguments missing" 2 || {
            ((DIE_ON_IOERR)) && exit $((SYSEXITS[IOERR]))
        }
        ((DIE_ON_USAGE)) && exit $((SYSEXITS[USAGE]))
        return $((SYSEXITS[USAGE]))
    fi

    local level="${1^^}"
    shift

    if [[ -z "${level}" ]]; then
        _log__send ERROR "${FUNCNAME[0]}: level not set" 2 || {
            ((DIE_ON_IOERR)) && exit $((SYSEXITS[IOERR]))
        }
        ((DIE_ON_USAGE)) && exit $((SYSEXITS[USAGE]))
        return $((SYSEXITS[USAGE]))
    fi
    if [[ "$#" -eq 0 ]]; then
        _log__send ERROR "${FUNCNAME[0]}: no message received" 2 || {
            ((DIE_ON_IOERR)) && exit $((SYSEXITS[IOERR]))
        }
        ((DIE_ON_USAGE)) && exit $((SYSEXITS[USAGE]))
        return $((SYSEXITS[USAGE]))
    fi

    # Standardize level and reject unrecognized
    case "${level}" in
    DEBUG | INFO | FATAL) ;;
    CRIT | CRITICAL) level="FATAL" ;;
    WARN | WARNING) level="WARN" ;;
    ERR | ERROR) level="ERROR" ;;
    *)
        _log__send ERROR "${FUNCNAME[0]}: unrecognized level ${level}" 2 || {
            ((DIE_ON_IOERR)) && exit $((SYSEXITS[IOERR]))
        }
        ((DIE_ON_USAGE)) && exit $((SYSEXITS[USAGE]))
        return $((SYSEXITS[USAGE]))
        ;;
    esac
    readonly level

    # Filter on default log level
    local -i rank=${_LOG_RANKS[${level}]:--1}
    local -i min=${_LOG_RANKS[${LOG_LVL}]:-1}
    ((rank < min)) && return $((SYSEXITS[SUCCESS]))

    _log__send "${level}" "$*" $((LOG_FD)) || {
        ((DIE_ON_IOERR)) && exit $((SYSEXITS[IOERR]))
    }
}

# -----------------------------------------------------------------------------
# log_multiline - Split one or more raw strings on newlines and log each line.
#
# Usage:
#   log_multiline LEVEL RAW_MESSAGE...
#
# Arguments:
#   LEVEL         Logging level passed through to log() (see log() for
#                 accepted values and DIE_ON_* behavior).
#   RAW_MESSAGE   One or more strings.  Each string is split on newlines;
#                 a trailing empty element produced by a final newline is
#                 discarded.  Empty or all-whitespace batches are a no-op
#                 and return success.
#
# Behavior:
#   - Temp files for the split are created with mktemp.  On failure the
#     function honors DIE_ON_UNAVAILABLE / DIE_ON_IOERR exactly as log()
#     does, and propagates the status returned by log() when the
#     corresponding DIE_ON_* flag is off.
#   - Every resulting line is emitted with
#       log LEVEL line || return $?
#     so a logging failure (DIE_ON_IOERR disabled) is visible to the caller.
#   - Cleanup of the temp files is performed by a RETURN EXIT trap that
#     chains any pre-existing RETURN and EXIT handlers.
#
# Returns:
#   SYSEXITS[SUCCESS] (0)     all lines accepted (or filtered) by log()
#   SYSEXITS[USAGE]           level missing (unless DIE_ON_USAGE)
#   SYSEXITS[UNAVAILABLE]     mktemp failed (unless DIE_ON_UNAVAILABLE)
#   SYSEXITS[IOERR]           printf/mapfile or downstream log() I/O failure
#                             (unless the corresponding DIE_ON_* flag exits)
#   (may exit)                when log() itself exits on FATAL or a DIE_ON_* flag
#
# Globals read:
#   DIE_ON_USAGE, DIE_ON_UNAVAILABLE, DIE_ON_IOERR, SYSEXITS
#
# Notes:
#   Relies on log() / _log__send for all actual output and fallbacks.
#   A re-entrancy guard is not required beyond the one already present
#   in _log__send, provided log_multiline is not itself called from a
#   trap that can re-enter it while a temp file is live. It is kept
#   here as a worst-case contingency mitigation.
# -----------------------------------------------------------------------------
log_multiline() {
    # Re-entrancy guard
    ((${_LOG_ML_IN_PROGRESS:-0})) && return $((SYSEXITS[SOFTWARE]))
    local -i _LOG_ML_IN_PROGRESS=1

    local -r level="${1:-}"
    shift
    local raw_batch log_msg err_tmp err_msg
    local -a batch
    local -i ec=0

    [[ -z "${level}" ]] && {
        err_msg="level positional argument required"
        ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[USAGE]))
    }
    if (($# == 0)); then
        err_msg="${FUNCNAME[0]}: no log positional arguments given"
        ((DIE_ON_USAGE)) && die $((SYSEXITS[USAGE])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[USAGE]))
    fi

    err_tmp=$(mktemp) || {
        err_msg="mktemp failed"
        ((DIE_ON_UNAVAILABLE)) && die $((SYSEXITS[UNAVAILABLE])) "${err_msg}"
        log ERROR "${err_msg}" || return $?
        return $((SYSEXITS[UNAVAILABLE]))
    }
    previous_return_trap="$(trap -p RETURN)"
    previous_exit_trap="$(trap -p EXIT)"
    # shellcheck disable=SC2064
    trap "rm -f '${err_tmp}' '${err_tmp}.data'; ${previous_return_trap#trap -- }; ${previous_exit_trap#trap -- }" RETURN EXIT

    for raw_batch in "$@"; do
        if ! printf '%s\n' "${raw_batch}" >"${err_tmp}.data" 2>"${err_tmp}"; then
            ec=$?
            err_msg="$(<"${err_tmp}")" || err_msg="(unable to read error output)"
            ((DIE_ON_IOERR)) &&
                die $((SYSEXITS[IOERR])) "printf failed (ec=${ec}, error=${err_msg})"
            log ERROR "printf failed (ec=${ec}, error=${err_msg})" || return $?
            return $((SYSEXITS[IOERR]))
        fi
        if ! mapfile -t batch <"${err_tmp}.data" 2>"${err_tmp}"; then
            ec=$?
            err_msg="$(<"${err_tmp}")" || err_msg="(unable to read error output)"
            ((DIE_ON_IOERR)) &&
                die $((SYSEXITS[IOERR])) "mapfile failed (ec=${ec}, error=${err_msg})"
            log ERROR "mapfile failed (ec=${ec}, error=${err_msg})" || return $?
            return $((SYSEXITS[IOERR]))
        fi
        [[ -z "${batch[-1]:-}" ]] && unset 'batch[-1]'
        if ((${#batch[@]} > 0)); then
            for log_msg in "${batch[@]}"; do
                log "${level}" "${log_msg}" || return $?
            done
        fi
    done

    rm -f "${err_tmp}" "${err_tmp}.data"
    trap - EXIT
}

# -----------------------------------------------------------------------------
# die - Log an error and terminate the process.
#
# Usage:
#   die CODE MESSAGE...
#
# Arguments:
#   CODE      Integer exit status (must match ^[1-9][0-9]+$; typically a
#             SYSEXITS value).  Invalid codes are replaced with
#             SYSEXITS[USAGE] after a diagnostic is logged.
#   MESSAGE   Diagnostic text passed to log ERROR.  Required.
#
# Behavior:
#   - Logs the message at ERROR via log().
#   - If log() returns non-zero (DIE_ON_IOERR disabled and the logging
#     channel failed), die() exits immediately with that status.
#   - Otherwise exits with CODE (or SYSEXITS[USAGE] if CODE was invalid
#     or no message was supplied).
#   - Never calls log FATAL, so it cannot recurse through log()'s
#     FATAL exit path.
#
# Returns:
#   Does not return. Always exits.
#
# Globals read:
#   SYSEXITS, DIE_ON_IOERR (indirectly via log)
# -----------------------------------------------------------------------------
die() {
    local -i rc=0
    if [[ "$#" -eq 0 ]]; then
        log ERROR "${FUNCNAME[0]}: no arguments received" || rc=$?
        ((rc > 0)) && exit $((rc))
        exit $((SYSEXITS[USAGE]))
    fi

    local -ir code="$1"
    shift
    if ! [[ "${code}" =~ ^[1-9][0-9]+$ ]]; then
        log ERROR "${FUNCNAME[0]}: invalid exit code received ${code} (message=$*)" || rc=$?
        ((rc > 0)) && exit $((rc))
        code=$((SYSEXITS[USAGE]))
    elif [[ "$#" -eq 0 ]]; then
        log ERROR "${FUNCNAME[0]}: called with no diagnostic message (code=${code})" || rc=$?
        ((rc > 0)) && exit $((rc))
        code=$((SYSEXITS[USAGE]))
    else
        log ERROR "$@" || rc=$?
        ((rc > 0)) && exit $((rc))
    fi

    exit $((code))
}

# -----------------------------------------------------------------------------
# zerodisk_mkfd - Create an unlinked temporary file descriptor.
#
# Opens a unique temporary file, unlinks it immediately, and returns the
# open file descriptor on stdout.  The caller receives a live fd that
# occupies no directory entry (the classic “zero-disk” pattern).
#
# Usage:
#   fd=$(zerodisk_mkfd) || return $?
#
# Behavior:
#   - Creates the file with mktemp under ${TMPDIR:-/tmp}.
#   - Opens it read/write via exec {fd}<>.
#   - Unlinks the name so the inode survives only as long as the fd.
#   - Rejects irregular fd numbers (kernel edge case) with EX_OSERR.
#   - Honors DIE_ON_UNAVAILABLE (mktemp failure) and DIE_ON_OSERR
#     (open or irregular-fd failure).  When the flag is clear the
#     function returns the corresponding SYSEXITS code after logging
#     at FATAL.
#
# Returns:
#   On success: prints the fd number and returns 0.
#   On failure: SYSEXITS[UNAVAILABLE] or SYSEXITS[OSERR]
#               (may exit via die() when the matching DIE_ON_* is set).
#
# Notes:
#   The caller is responsible for closing the fd (zerodisk_close or
#   exec {fd}<&-).  Failure to close leaks the underlying inode until
#   process exit.
# -----------------------------------------------------------------------------
zerodisk_mkfd() {
    local tmp fd err_msg

    # Portable form: template must end in XXXXXX; avoid -t/--tmpdir
    # (BusyBox).  Diagnostics are not parsed; only the exit status matters.
    tmp=$(mktemp "${TMPDIR:-/tmp}/init.XXXXXX") || {
        err_msg="${FUNCNAME[0]}: tempfile creation failed"
        ((DIE_ON_UNAVAILABLE)) && die $((SYSEXITS[UNAVAILABLE])) "${err_msg}"
        log FATAL "${err_msg}" || return $?
        return $((SYSEXITS[UNAVAILABLE]))
    }
    exec {fd}<>"${tmp}" || {
        err_msg="${FUNCNAME[0]}: failed to open fd"
        rm -f -- "${tmp}"
        ((DIE_ON_OSERR)) && die $((SYSEXITS[OSERR])) "${err_msg}"
        log FATAL "${err_msg}" || return $?
        return $((SYSEXITS[OSERR]))
    }

    # Screen for degraded kernel fd handling (extreme border case)
    if ! [[ "${fd}" =~ ^([3-9]|[1-9][0-9]+)$ ]]; then
        err_msg="${FUNCNAME[0]}: kernel returned irregular fd"
        exec {fd}<&- 2>/dev/null || true
        ((DIE_ON_OSERR)) && die $((SYSEXITS[OSERR])) "${err_msg}"
        log FATAL "${err_msg}" || return $?
        return $((SYSEXITS[OSERR]))
    fi

    rm -f -- "${tmp}" || true
    printf '%s\n' "${fd}"
}

# -----------------------------------------------------------------------------
# zerodisk_consume - Read all data from an unlinked temporary fd.
#
# Reads the entire contents of a file descriptor previously returned by
# zerodisk_mkfd (null-delimited read) and writes it to stdout.
#
# Usage:
#   zerodisk_consume [--fail-empty] [--] FD
#
# Options:
#   --fail-empty   Treat a zero-length read as an error (EX_IOERR).
#   --             End of options.
#
# Arguments:
#   FD             Open file descriptor previously returned by
#                  zerodisk_mkfd.  Must be an integer ≥ 3.
#                  FDs 0, 1 and 2 are rejected as a contract violation
#                  (EX_USAGE) and are never closed.
#
# Behavior:
#   - Performs a single null-delimited read (-d '').
#   - On --fail-empty and an empty result, closes the fd, logs at FATAL,
#     and returns EX_IOERR (or dies if DIE_ON_IOERR is set).
#     NOTE: The fd is closed only after the fd check has succeeded, so the
#     runner’s standard streams cannot be affected.
#   - Does not call die() on usage errors (unrecognized option or invalid
#     fd) so that a still-open fd is not abandoned; the caller remains
#     responsible for closing it.
#   - Always leaves the fd open on the success path; the caller must
#     close it.
#
# Returns:
#   On success: prints the captured data and returns 0.
#   On failure: SYSEXITS[USAGE] or SYSEXITS[IOERR]
#               (may exit via die() only on the IOERR path when
#               DIE_ON_IOERR is set).
#
# Notes:
#   The read is not size-limited.  Callers that must bound memory should
#   impose their own limit before invoking this helper.
#   Not suitable for long-lived byte streams, NUL-containing data, or
#   orchestrator-mediated fd hand-off between concurrent runners.
#   Those scenarios require a framed protocol and a non-closing reader.
# ------------------------------------------------------------------------------
zerodisk_consume() {
    local -i fail_on_empty=0
    local -i append_nl=0
    local -i enforce_nl=0
    local err_msg

    # Note to maintainer:
    # Argument parsing should never die, even if DIE_ON_CONFIG is set;
    # fd inode is still open and will leak
    while (($# > 0)); do
        case "$1" in
        --fail-empty)
            fail_on_empty=1
            shift
            ;;
        --append-missing-lf)
            if ((enforce_nl)); then
                log ERROR "${FUNCNAME[0]}: unrecognized option $1" || return $?
                return $((SYSEXITS[USAGE]))
            elif ((append_nl)); then
                log ERROR "${FUNCNAME[0]}: unrecognized option $1" || return $?
                return $((SYSEXITS[USAGE]))
            fi
            append_nl=1
            shift
            ;;
        --fail-no-lf)
            if ((enforce_nl)); then
                log ERROR "${FUNCNAME[0]}: unrecognized option $1" || return $?
                return $((SYSEXITS[USAGE]))
            elif ((append_nl)); then
                log ERROR "${FUNCNAME[0]}: unrecognized option $1" || return $?
                return $((SYSEXITS[USAGE]))
            fi
            enforce_nl=1
            shift
            ;;
        --)
            shift
            break
            ;;
        *)
            # Do not die, even if DIE_ON_CONFIG is set;
            # fd likely still open
            log ERROR "${FUNCNAME[0]}: unrecognized option $1" || return $?
            return $((SYSEXITS[USAGE]))
            ;;
        esac
    done
    readonly fail_on_empty append_nl

    local _fd="${1:-}"
    [[ "${_fd}" =~ ^([3-9]|[1-9][0-9]+)$ ]] || {
        # Don't die here either; EX_USAGE handling must be consistent
        log ERROR "${FUNCNAME[0]}: invalid fd ${_fd}" || return $?
        return $((SYSEXITS[USAGE]))
    }
    local -ir fd=$((_fd))

    # Pull all available message data from the fd stream
    local msg_data
    IFS= read -r -d '' -u "${fd}" msg_data || true
    if ((fail_on_empty)) && [[ -z "${msg_data}" ]]; then
        err_msg="${FUNCNAME[0]}: no output received over fd ${fd}"
        exec {fd}<&- 2>/dev/null || true
        ((DIE_ON_IOERR)) && die $((SYSEXITS[IOERR])) "${err_msg}"
        log FATAL "${err_msg}" || return $?
        return $((SYSEXITS[IOERR]))
    fi

    # Optionally guarantee output is newline-terminated
    if [[ "${msg_data}" != *$'\n' ]]; then
        if ((enforce_nl)); then
            printf -v err_msg '%s: message data is not LF terminated (message=%q)' \
                "${FUNCNAME[0]}" "${msg_data}"
            log_multiline ERROR "${err_msg}"
            ((DIE_ON_CONFIG)) && die $((SYSEXITS[DATAERR])) "${FUNCNAME[0]}: terminating session"
            return $((SYSEXITS[DATAERR]))
        fi
        ((append_nl)) && msg_data="${msg_data}"$'\n'
    fi
    # Return stream data over stdout
    printf '%s' "${msg_data}"
}

# -----------------------------------------------------------------------------
# zerodisk_close - Close a zero-disk temporary file descriptor.
#
# Closes the given fd if it is still open.  The operation is idempotent;
# closing an already-closed fd is not an error.
#
# Usage:
#   zerodisk_close FD
#
# Arguments:
#   FD   File descriptor previously returned by zerodisk_mkfd.
#        Must be an integer ≥ 3.  FDs 0, 1 and 2 are rejected as a
#        contract violation (EX_USAGE) and are never closed.
#
# Behavior:
#   - Validates the fd number before attempting the close.
#   - Performs exec {fd}<&- and ignores failure (already-closed or
#     otherwise invalid descriptors are not fatal).
#   - Does not call die().  An illegal fd is treated as a usage error
#     so that a corrupted variable cannot cause the helper to terminate
#     the process while a real descriptor remains open.
#
# Returns:
#   0 on success (including already-closed).
#   SYSEXITS[USAGE] if FD is not an integer ≥ 3.
#
# Notes:
#   No recovery of a lost or overwritten fd is attempted.  A future
#   private registry could provide that capability; it is out of scope
#   for the current helper.
# -----------------------------------------------------------------------------
zerodisk_close() {
    if [[ "$#" -eq 0 ]]; then
        log ERROR "${FUNCNAME[0]}: fd not given" || return $?
        return $((SYSEXITS[USAGE]))
    fi
    local -ir fd="$1"

    [[ "${fd}" =~ ^([3-9]|[1-9][0-9]+)$ ]] || {
        # Don't die, even if DIE_ON_CONFIG is set; fd still open
        # so allow for caller recovery handling
        log ERROR "${FUNCNAME[0]}: invalid fd ${fd}" || return $?
        return $((SYSEXITS[USAGE]))
    }

    exec {fd}<&- 2>/dev/null || true
}
