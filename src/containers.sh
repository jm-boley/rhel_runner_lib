# shellcheck shell=bash
# containers.sh

[[ -z "${_LIB_CORE_SOURCED:-}" ]] && return 70
[[ -n "${_LIB_CONTAINERS_SOURCED:-}" ]] && return 0
declare -ir _LIB_CONTAINERS_SOURCED=1


# NOTICE: This list MUST be kept up-to-date. Any dependencies not
# present should be added ASAP as the library is updated.
declare -a _LIB_CONTAINERS_REQS=(
    podman
)
require "${_LIB_CONTAINERS_REQS[@]}" || exit $?
unset -a _LIB_CONTAINERS_REQS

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
