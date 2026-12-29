# shellcheck shell=bash
[[ -z "${_LIB_CORE_SOURCED:-}" ]] && return 70
[[ -n "${_LIB_CONTAINERS_SOURCED:-}" ]] && return 0
declare -ir _LIB_CONTAINERS_SOURCED=1

# -----------------------------------------------------------------------------
# containers.sh - Container inspection and lifecycle helpers.
#
# Provides functions that query container images, poll container readiness,
# and start (or create) a container. All helpers assume the core library
# has already been sourced and that the session integrity gates have passed.
#
# Load-time contract
# ------------------
# This file must be sourced after 0-core.sh. It aborts with EX_SOFTWARE if
# _LIB_CORE_SOURCED is unset. On successful load it sets
# _LIB_CONTAINERS_SOURCED and probes for the following external
# dependency:
#
#   podman
#
# A missing dependency aborts with EX_UNAVAILABLE.
#
# Public functions
# ----------------
#   verify_image      Test whether a container image exists in local storage.
#   verify_container  Poll until a container is running (and healthy if a
#                     healthcheck is defined).
#   start_container   Create or start the configured container and wait
#                     until it is ready.
#
# Interactive use is unsupported. See the individual function docboxes for
# usage, return codes, and residual risks.
#
# Author: Joshua Boley (jm.boley.se@gmail.com)
# -----------------------------------------------------------------------------

# NOTICE: This list MUST be kept up-to-date. Any dependencies not
# present should be added ASAP as the library is updated.
declare -a _LIB_CONTAINERS_REQS=(
    podman
)
require "${_LIB_CONTAINERS_REQS[@]}" || exit $?
unset -a _LIB_CONTAINERS_REQS

# -----------------------------------------------------------------------------
# verify_image - Test whether a container image exists in local storage.
#
# Usage:
#   verify_image IMAGE_NAME
#
# Arguments:
#   IMAGE_NAME        Name (or name:tag) of the image to query.
#
# Behavior:
#   - Invokes `podman image exists`.
#   - Exit status 0 from podman is success.
#   - Exit status 1 is mapped to EX_CONFIG (image not found) and logged.
#   - Any other non-zero status is treated as an unexpected podman failure
#     and calls die() with EX_SOFTWARE.
#
# Returns:
#   0                       Image exists in local storage.
#   SYSEXITS[CONFIG]        Image not found.
#   (exits via die() with SYSEXITS[SOFTWARE] on unexpected podman failure)
#
# Globals read:
#   SYSEXITS
#
# Notes:
#   `podman image exists` produces no stdout or stderr on the success or
#   "not found" paths. The function relies solely on the exit status.
# -----------------------------------------------------------------------------
verify_image() {
    local -r image_name="${1:?"${RUNNER}:${FUNCNAME[0]}": image_name not given}"
    local -i rc=$((SYSEXITS[SUCCESS]))

    # Note: 'podman image exists <img>' generates no stdout/stderr output
    podman image exists "${image_name}" || rc=$?
    ((rc == SYSEXITS[SUCCESS])) && return 0
    case "${rc}" in
    1)
        log ERROR "image ${image_name} not found"
        return $((SYSEXITS[CONFIG]))
        ;;
    *)
        die $((SYSEXITS[SOFTWARE])) "FATAL: podman failed to query local storage for ${image_name}"
        ;;
    esac
}

# -----------------------------------------------------------------------------
# verify_container - Poll until a container is running (and healthy if defined).
#
# Usage:
#   verify_container [--tries N] [--sleep SECONDS] [--] CONTAINER_NAME
#
# Options:
#   --tries N         Maximum number of poll attempts (default 3). Must be a
#                     positive integer.
#   --sleep SECONDS   Seconds to wait between attempts (default 1). Must be a
#                     positive integer.
#   --                End of options.
#
# Arguments:
#   CONTAINER_NAME    Name of the container to inspect.
#
# Behavior:
#   - First attempts to read .State.Health.Status via podman inspect.
#   - healthy  -> success.
#   - unhealthy -> success with a WARN log (container is running).
#   - starting / other -> continue polling.
#   - none or empty -> fall back to .State.Running and continue polling.
#   - When the healthcheck path is abandoned, success is defined as
#     .State.Running == true.
#   - Unrecognized options or non-integer values for --tries / --sleep call
#     die() with EX_USAGE.
#   - On timeout the function logs an error and returns 1.
#
# Returns:
#   0                       Container is running (and healthy, if a
#                           healthcheck is defined).
#   1                       Timed out waiting for the container.
#   (exits via die() with SYSEXITS[USAGE] on invalid options)
#
# Globals read:
#   SYSEXITS
#
# Notes:
#   The function treats an unhealthy but running container as success so
#   that callers can decide how to handle the degraded state. It does not
#   itself restart or stop the container.
# -----------------------------------------------------------------------------
verify_container() {
    local -i tries=3
    local -i sleep_duration=1
    while (($# > 0)); do
        case "$1" in
        --tries)
            shift
            [[ "$1" =~ ^[1-9][0-9]*$ ]] ||
                die $((SYSEXITS[USAGE])) "${FUNCNAME[0]}: non-integer --tries value $1"
            tries=$(($1))
            shift
            ;;
        --sleep)
            shift
            [[ "$1" =~ ^[1-9][0-9]*$ ]] ||
                die $((SYSEXITS[USAGE])) "${FUNCNAME[0]}: non-integer --sleep value $1"
            sleep_duration=$(($1))
            shift
            ;;
        --)
            shift
            break
            ;;
        -*)
            die $((SYSEXITS[USAGE])) "${FUNCNAME[0]}: unrecognized option $1"
            ;;
        *)
            break
            ;;
        esac
    done
    readonly tries sleep_duration
    local -r container_name="${1:?"${RUNNER}:${FUNCNAME[0]}": container_name not given}"
    local status=""

    local -i use_healthcheck=1
    while ((tries > 0)); do
        if ((use_healthcheck)); then
            status="$(podman inspect --format '{{.State.Health.Status}}' "${container_name}")" 2>/dev/null || status="none"

            case "${status}" in
            healthy)
                log DEBUG "${container_name} running and healthy"
                return $((SYSEXITS[SUCCESS]))
                ;;
            unhealthy)
                log WARN "${container_name} running but unhealthy"
                return $((SYSEXITS[SUCCESS]))
                ;;
            starting)
                log DEBUG "${container_name} still starting"
                ;;
            none | "")
                # No healthcheck defined or inspect failed - fall back to Running
                use_healthcheck=0
                continue
                ;;
            *)
                log DEBUG "${container_name} in state ${status}; waiting"
                ;;
            esac
        else
            status="$(podman inspect --format '{{.State.Running}}' "${container_name}" 2>/dev/null)" || status="false"
            [[ "${status}" == "true" ]] && {
                log DEBUG "${container_name} is running"
                return 0
            }
            log DEBUG "${container_name} not yet running"
        fi

        ((tries--))
        sleep "${sleep_duration}"
    done
    log ERROR "timed out waiting for ${container_name}"
    return 1
}

# -----------------------------------------------------------------------------
# start_container - Create or start the Minecraft container and wait until ready.
#
# Usage:
#   start_container
#
# Behavior:
#   - If the container named by the global MC does not exist:
#       * Builds a `podman run -d` command that includes
#         --userns=keep-id, --restart unless-stopped, EULA=TRUE,
#         every key/value pair from the LAUNCH_CFG associative array,
#         and a volume mount of DATA to /data:Z.
#       * On failure, captures stderr and calls die() with EX_SOFTWARE.
#       * Sets a longer poll window (90 tries × 10 s) and disables log
#         tailing for the first start.
#   - If the container already exists, issues `podman start`.
#   - Starts `podman logs -f` in the background (with --tail when
#     appropriate) so the caller can see startup output.
#   - Installs an INT/TERM trap that kills and reaps the log follower.
#   - Calls verify_container (with the extended tries/sleep values on a
#     fresh start) and waits for it to report success.
#   - On success logs an INFO message and cleans up the log follower.
#   - On timeout logs a WARN and returns 1 after cleanup.
#
# Returns:
#   0                       Container is running (and healthy if defined).
#   1                       Timed out waiting for the container.
#   (exits via die() with SYSEXITS[SOFTWARE] if podman run fails)
#
# Globals read:
#   MC, IMAGE, DATA, LAUNCH_CFG, SYSEXITS
#
# Notes:
#   The function assumes the caller has already validated that the image
#   exists (see verify_image) and that the DATA directory is usable.
#   It does not itself stop a running container; that responsibility
#   belongs to the caller.
# -----------------------------------------------------------------------------
start_container() {
    local -i tail=50
    local -i tries=0
    local -i sleep=0
    local -a cmd
    local stdout err_tmp err_msg

    if ! podman container exists "${MC}" 2>/dev/null; then
        log INFO "creating new ${MC} instance from ${IMAGE}"
        tail=0
        tries=90
        sleep=10

        # Create podman run command
        cmd=(
            podman run -d
            --name "${MC}"
            --userns=keep-id
            --restart unless-stopped
            -e EULA=TRUE
        )
        for envar in "${!LAUNCH_CFG[@]}"; do
            cmd+=(-e "${envar}=${LAUNCH_CFG[${envar}]}")
        done
        cmd+=(
            -v "${DATA}:/data:Z"
            "${IMAGE}"
        )
        err_tmp=$(mktemp)
        trap 'rm -f "${err_tmp}"' INT TERM
        stdout="$("${cmd[@]}" 2>"${err_tmp}")" || {
            err_msg="$(<"${err_tmp}")"
            rm -f "${err_tmp}"
            die $((SYSEXITS[SOFTWARE])) "failed to create ${MC}: ${err_msg}"
        }
        rm -f "${err_tmp}"
        trap - INT HUP
        log DEBUG
    else
        log INFO "starting container ${MC}"
        podman start "${MC}"
    fi

    # Follow logs in the background
    local log_pid
    cmd=(podman logs -f)
    ((tail > 0)) && cmd+=("--tail=${tail}")
    cmd+=("${MC}")
    "${cmd[@]}" &
    log_pid=$!

    # Make sure we always reap the follower
    cleanup() {
        kill "${log_pid}" 2>/dev/null || true
        wait "${log_pid}" 2>/dev/null || true
    }
    trap cleanup INT TERM

    # Poll for healthy container
    cmd=(verify_container)
    ((tries > 0)) && cmd+=(--tries "${tries}")
    ((sleep > 0)) && cmd+=(--sleep "${sleep}")
    cmd+=("${MC}")
    if "${cmd[@]}"; then
        log INFO "${MC} is up"
        cleanup
    else
        log WARN "Timed out waiting for ${MC}"
        cleanup
        return 1
    fi
}
