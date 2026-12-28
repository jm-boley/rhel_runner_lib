# RHEL Runner Library

![Status](https://img.shields.io/badge/Status-Alpha-yellow)
![Version](https://img.shields.io/badge/Version-0.1.2--alpha-blue)
![Platform](https://img.shields.io/badge/Platform-RHEL_9%2B-red?logo=redhat&logoColor=white)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow)](LICENSE.md)
![Shell](https://img.shields.io/badge/Shell-Bash_4.4%2B-blue?logo=gnubash&logoColor=white)
![ShellCheck](https://img.shields.io/badge/ShellCheck-passing-brightgreen)
[![Compliance](https://img.shields.io/badge/Compliance-Agent_Policy-informational)](AGENT_POLICY.md)

> [!WARNING]
> **Alpha / Active Development:** This repository is currently in early alpha (`v0.1.2`) while core scaffolding, compliance pipelines, and APIs are being established. Interfaces and file layouts are subject to breaking changes without notice.

A hardened Bash library that supplies the primitives needed to build non-interactive runners and orchestrators for CI/CD and automation. It is written to RHEL SysGov-aligned standards and is intended for environments where auditability, explicit failure modes, and least-privilege constraints matter.

**Author:** Joshua Boley (jm.boley.se@gmail.com)  
**Code reviews:** Performed against RHEL SysGov guidelines [`AGENT_POLICY.md`](AGENT_POLICY.md).
**Version:** 0.1.2 (alpha)

## Purpose

Supply a minimal, auditable foundation that lets a runner or orchestrator:

- Emit structured, fallback-protected log messages
- Terminate with documented `<sysexits.h>` codes
- Validate and canonicalize paths supplied by automation
- Verify required external commands
- Operate safely under `set -u` and `pipefail`

The library is deliberately small. It does not attempt to be a general-purpose scripting framework. It exists to give automation authors a shared, reviewable set of contracts so that individual runners do not have to re-implement logging, path safety, or termination policy.

## Intended consumers

Non-interactive runners invoked from git hooks, CI jobs, or other automation. Interactive use is unsupported.

## Requirements and dependencies

### Shell environment

The library requires Bash 4.4 or later for namerefs, associative arrays, and
other contemporary usage support. Library functions assume execution in a
non-interactive TTY session; PTY use is unsupported and untested. PTY use is
strictly at the callers’ own risk.

The library offers best-effort support for BusyBox/musl userland environments.
BSD is untested and unsupported (see
[Portability and limitations](#portability-and-limitations) below).

### External coreutils and extras

The core library functions assume the following are available to the process user’s TTY session:

- GNU coreutils
- `realpath` (or a compatible implementation; see `NONGLIBC_COREUTILS` / `UNSAFE_COREUTILS`)
- `mktemp`
- `timeout`
- `whoami` (for auditable logging)
- `grep`
- `dirname`

**Note**: Optional helper sources (e.g., [containers.sh](src/containers.sh)) will have additional requirements. Consult the preamble documentation for each you intend to source for the specifics.

## Library layout and helpers
The library is organized into load-ordered companion files under `src/`. Callers source `0-core.sh` first; subsequent files assume it has already established the environment.

- **Core (0-core.sh)**
  Logging (log, log_multiline), termination (die), dependency checking (require), path validation (validate_path), and zero-disk temporary file descriptors (zerodisk_mkfd, zerodisk_consume, zerodisk_close). Also performs the load-time privilege gate, coreutils flavor probe, and session integrity checks.

- **Validation (1-validation.sh)**
  Higher-level path and configuration helpers that build on validate_path. Includes JSON shape validation support used by runners that consume declarative payloads.

- **Containers (containers.sh)**
  Helpers for inspecting and managing Podman/Docker-style containers (existence checks, health polling, start/stop orchestration). Intended for runners that deploy or test containerized workloads.

- **Runner scaffolding (runner.sh)**
Shared patterns for staging, deployment, and revision handling. Used by project-specific runners that need to coordinate repository content with a container data directory (early WIP; subject to change and partial migration to `containers.sh`).

Additional helpers may be added as companion files. Each file is expected to begin with a preamble guard that aborts unless `0-core.sh` has already been sourced.

Agent scaffolding for auditing, reporting and other control artifacts includes:
- Compliance artifacts located under [`auditing/`](auditing/) ([`REVIEWS.md`](auditing/REVIEWS.md), [`REMEDIATIONS.md`](auditing/REMEDIATIONS.md)).
- A [`FORMATTING.md`](FORMATTING.md) ruleset for agent-generated compliance artifacts (review annotations, remediations, and human-readable report generation specifications).
- A versioned policy control matrix in [`AGENT_POLICY.md`](AGENT_POLICY.md).
- Regimen-compliant procedural control loop instructions in [`AGENTS.md`](AGENTS.md).

## Usage

### Sourcing the library

The library is designed to be sourced, not executed. Callers must source `src/0-core.sh` first; every subsequent file begins with a preamble guard that aborts unless `_LIB_CORE_SOURCED` is set.

On source, [`0-core.sh`](src/0-core.sh) performs a fixed sequence of load-time checks before any function definitions are made available. Failure of any check causes an immediate exit with a documented `sysexits.h` code and a diagnostic on stderr. The checks are:

- **Privilege gate** — Aborts with `EX_NOPERM` if `EUID` is 0, if `id -u` reports 0, or if `SUDO_UID` / `SUDO_USER` is set. Root execution is unsupported. (NIST AC-6; DISA SRG-OS least-privilege rules)
- **Session integrity** — Verifies that required environment variables (`HOME`, `PATH`, `TERM`, and others documented in the source) are present and non-empty. A missing or empty variable is treated as a degraded TTY and aborts with `EX_SOFTWARE`. (NIST AU-2, CM-6, SI-7)
- **Shell-option contract** — Requires that the caller has already enabled `set -u` and `set -o pipefail`. Absence is an environment defect. (NIST CM-6, SI-11)
- **POSIX / bash built-ins probe** — Confirms that the built-ins the library itself relies on (`command`, `type`, `printf`, `read`, `mapfile`, `local`, `[[ ]]`, etc.) are present and functional. A minimal or “pure POSIX” bash that has omitted any of them is rejected. (NIST CM-6, SI-7)
- **External utilities probe** — Calls `require()` (documented below) on the core set of externals (`realpath`, `mktemp`, `timeout`, `whoami`, `grep`, `dirname`). A missing utility aborts with `EX_UNAVAILABLE`. (NIST AU-2, CM-6)
- **Coreutils flavor probe** — Sets the readonly flag `NONGLIBC_COREUTILS` when a non-GNU implementation is detected. When the flag is set, certain helpers enable additional best-effort safety nets; the library does not claim full compatibility with BusyBox/musl or other non-glibc environments. (NIST CM-6, SI-7; residual risk explicitly documented)

**Note**: Companion library sources ([`1-validation.sh`](src/validation), [`containers.sh`](src/containers.sh), etc.) probe for their own unique dependencies (if any) and abort with `EX_UNAVAILABLE` if a utility is missing.

These checks are intentional and non-optional. They exist so that a runner fails fast and auditable rather than continuing in a partially initialized state. Operators who need different behavior should wrap the source in their own preamble and handle the documented exit codes; the library itself does not provide an escape hatch for the privilege or built-in probes.

### Logging and die()

Library helpers and scaffolding log all events to a reporting file descriptor (`stderr` by default). The `log()` and `log_multiline()` functions described below never terminate the process; only `die()` or an explicit exit after a `DIE_ON_*` test may do so. This separation keeps diagnostic output available even when a runner chooses to continue after a non-fatal condition. The [`src/0-core.sh`](src/0-core.sh) file may be consulted for detailed, per-function usage and side-effects (if any) details. 

- **`log()`** — Emits a single structured line. Useful for discrete events (a path validation failure, a missing dependency, a container state transition). It normalizes the severity level, applies the configured log threshold, and falls back to stderr then echo if the primary descriptor fails.
- **`log_multiline()`** — Accepts one or more strings that may contain embedded newlines, splits them into individual lines, and passes each line to log(). Useful when a helper produces multi-line diagnostic output (for example, the stderr of an external command or a multi-paragraph configuration error) and you want every line to carry the same timestamp, level, and source attribution.

Callers may adjust two globals before sourcing the library (or immediately after) to control logging behavior:

- **`LOG_LVL`** — Minimum severity that will be emitted (default INFO). Messages below this threshold are discarded. Recognized values are the same normalized levels used by log() (DEBUG, INFO, WARN, ERROR, FATAL).
- **`LOG_FD`** — File descriptor to which log lines are written (default 2, stderr). This may be set when a runner wants to send structured logs to a dedicated descriptor while leaving stderr free for other output.

The library also provides (and internally uses) a **`die()`** function for unrecoverable errors, which internally calls `log()` and exits with a caller-provided exit code and message. Callers may configure the library's internal `die()` usage policy with the following policy control knobs:

- **`DIE_ON_USAGE`** — Die on helper API contract violations.
- **`DIE_ON_CONFIG`** — Die on caller-supplied argument and data errors. Also fires for `EX_DATAERR` category errors.
- **`DIE_ON_SOFTWARE`** — Die on internal logic errors and invalid dependency output.
- **`DIE_ON_IOERR`** — Die on I/O errors, such as broken file descriptor redirection.
- **`DIE_ON_UNAVAILABLE`** — Die when an expected system or environment resource is unavailable.
- **`DIE_ON_OSERR`** — Die on unrecoverable O/S errors, such as file descriptor exhaustion.
- **`DIE_ON_OSFILE`** — Die when an expected system or service configuration file is missing.

**Note**: All `DIE_ON_*` flags are "on" by default. Callers must opt-out if they intend to provide their own recovery paths. Also, system and service UNIX sockets (e.g., `/run/systemd/journal/socket`, `/run/openvswitch/db.sock`, etc.) are *always* considered resources; callers should manage `DIE_ON_UNAVAILABLE` (and expect `SYSEXITS[UNAVAILABLE]` return codes) when library functions are used with sockets.

### Exit and return codes

The library adopts the `sysexits.h` range (64–78) and a small predicate contract so that every failure mode is both machine-readable and auditable. On regulated infrastructure this gives operators a stable vocabulary for correlating runner exits with control objectives (for example, AU-2 / AU-3 audit-record content, AU-6 review, and CM-6 configuration settings). The same codes also supply the evidence trail needed for graceful-degradation and recovery reviews: an `EX_IOERR` or `EX_UNAVAILABLE` is distinguishable from an `EX_SOFTWARE` logic error, and a predicate returning `UNKNOWN` (3) explicitly records that an external dependency prevented evaluation rather than that the library itself failed.

#### Conventions

All fatal, configuration, I/O, usage, and permission conditions use the `sysexits.h` range (64–78). The symbolic names are provided by the read-only associative array SYSEXITS:
```bash
declare -iA SYSEXITS=(
    [SUCCESS]=0      # Completed w/o errors
    [USAGE]=64       # API usage violation
    [DATAERR]=65     # User data format errors
    [NOINPUT]=66     # Input file missing or unreadable
    [UNAVAILABLE]=69 # System resource/dependency missing
    [SOFTWARE]=70    # Internal logic error
    [OSERR]=71       # System/OS operations failure (pipes, fork)
    [OSFILE]=72      # Critical system file is missing, unreadable or malformed
    [CANTCREAT]=73   # Unable to create user requested file
    [IOERR]=74       # I/O error during file operation
    [NOPERM]=77      # User process lacks permissions (DAC)
    [CONFIG]=78      # Invalid configuration or argumentation
)
readonly SYSEXITS
```

**Note**: `EX_OSFILE` (and the associated `DIE_ON_OSFILE` policy toggle) has strictly limited utility for standard runner and orchestration scripts; provisioning and root-level control scripts are out of scope for this library. It is included in the documentation strictly for accuracy pending a final decision regarding its disposition, and is subject to removal at any time.

#### Predicate results

Helpers that answer a yes/no question use a distinct contract:
- 0 passed / true
- 1 failed / false
- 3 indeterminate (external state prevented evaluation; not a
    policy violation)

These values are exposed as the read-only associative array PRED_RCS:
```bash
declare -iA PRED_RCS=(
    [PASSED]=0    # Pass/true
    [FAILED]=1    # Fail/false
    [UNKNOWN]=3   # Inconclusive (e.g., dependency failure)
)
readonly PRED_RCS
```
**Note:** `UNKNOWN` is *only* used when external failure modes cannot be determined. In all other cases an appropriate `EX_*` code is returned to the caller for environment failure signaling and traceability.

### Requiring dependencies

The library provides (and internally uses) a **`require()`** function that safely probes the environment for the presence of a list of callable dependencies. It is highly recommended that runner scripts incorporate the `require()` function into their own pre-flight checks at their earliest convenience. For example:
```bash
# In preamble:
DIE_ON_UNAVAILABLE=0
...

# Verify that python3 and the RabbitMQ server and utilities are callable from the user TTY
require python3 rabbitmq-server rabbitmqctl rabbitmq-diagnostics rabbitmq-queues ||
  die $((SYSEXITS[UNAVAILABLE])) "${BASH_SOURCE[0]##*/}: required dependencies not found; aborting..."

# Or alternatively:
if ! require python3 rabbitmq-server; then
  log ERROR "required dependencies missing; entering degraded mode"
  # recovery path continues here
fi
```

Missing dependencies are automatically logged via `log()` after the checks are performed; callers are not required to retrieve details over `stderr` for logging.

**Note:** `require()` internally calls `die()` if dependencies are not found and `DIE_ON_UNAVAILABLE` is "on" (the default). When `DIE_ON_UNAVAILABLE` is turned off—recommended for callers that provide their own fallback paths—the first call pattern (above) will replicate that behavior when pre-flight checks must fast-fail execution at startup but recovery paths are otherwise required.

## Library policy limitations and guarantees

### Termination

`DIE_ON_*` flags (`DIE_ON_USAGE`, `DIE_ON_CONFIG`, `DIE_ON_IOERR`, etc.)
decide whether a given class of error calls `die()` or returns the
corresponding `SYSEXITS` code. All flags default to enabled. `log()`
never exits; only `die()` or an explicit exit after a flag test may
terminate the process.

### Privilege constraint

Root execution is unsupported; bare-metal and provisioning use cases
belong to dedicated platforms. The library aborts with `EX_NOPERM` if
sourced with EUID 0. It also rejects any environment in which `id -u`
reports 0 or `SUDO_UID`/`SUDO_USER` is set.

### Path handling

Paths supplied by external automation are canonicalized (`realpath`)
and rejected if they resolve to `/` or to any entry in
`SYS_FORBIDDEN_DIRS`. Unless an explicit relaxation option is given,
the canonical result must also lie under `$HOME`.

### Shell options

The library requires the caller to have already enabled:

- `set -u`
- `set -o pipefail`

Functions that must inspect possibly-unset namerefs locally relax
nounset and restore it before returning or calling `log`/`die`.

### Logging

All diagnostic output goes through `log()` / `log_multiline()`, which
guarantee a stderr (and ultimately `echo`) fallback if the primary
log fd fails. `FATAL` is a severity level only; it does not itself
terminate.

### Bootstrap constraint

Directory resolution and the initial source of this file must be
performed by the runner preamble. This library cannot locate itself.

### Session integrity and coreutils safety

The library automatically performs session diagnostics when sourced.
It checks that the standard TTY environment variables (`HOME`,
`PATH`, `TERM`, etc.) are set and not empty. It also checks that the
following Bash externals are present and callable:

- `realpath`
- `mktemp`
- `timeout`
- `whoami`
- `grep`
- `dirname`

Failure of (or a missing) dependency is considered a session defect
and will cause sourcing to fast-fail with the related diagnostic
message returned over stderr.

**Note:** The same function used internally by the library to test
for dependencies is made available to callers for their own use (see
the `require()` function documentation for details).

The library additionally checks that the common POSIX built-ins used
by library functions are present and usable. Note that sourcing may
fail on minimalist distributions; it is the author’s position that
such distributions are unsafe and not suited to non-interactive
orchestration.

The library also tests for non-glibc implementations and sets the
readonly flag `NONGLIBC_COREUTILS` when found. When the flag is set,
library functions that invoke coreutils binaries enable additional,
best-effort safety nets. See the
[Portability and limitations](#portability-and-limitations) section
below.

## Portability and limitations

This library targets the GNU glibc coreutils implementation,
and generally expects Bash externals to behave according to that
standard. BusyBox/musl coreutils behavior may diverge. The
library makes best-effort attempts to provide additional
safeguards for environments (e.g., Alpine-based images) that
rely on them, but full compatibility is not guaranteed in all
cases and use of this library with BusyBox or similar minimal
implementations is at the operator's risk. The core library
file will log the presence of a non-glibc environment to stderr
if detected. Detection is best-effort but not guaranteed for
all possible host configurations.

The library will attempt to detect a degraded environment, and
will fast-fail with a corresponding diagnostic over stderr if
possible. The library cannot (and does not attempt to) diagnose
degraded or misbehaving Bash externals beyond logging when
failure and recovery paths are taken, regardless of the
coreutils implementation.

*NOTICE to BSD host administrators*: This library does not
guarantee compatibility with BSD distributions. BSD is untested
and unsupported, and future support is unlikely. Deployment of
this library to BSD hosts is at the operator's risk.

## Future considerations

### Deferred features
- Orchestrator-mediated zero-disk fd hand-off between concurrent
processes. Would require a separate framed, non-closing reader;
zerodisk_consume MUST NOT be extended for that purpose.
- Private zerodisk fd registry (associative array keyed by a
caller-supplied or generated recovery token, with optional PID
attribution) so a corrupted or overwritten fd variable can be
reclaimed.  Companion idea: zerodisk_mkfd returns
"<fd> <recovery-token>" on stdout; callers that wish to participate
store the token separately and later pass it to a recovery helper.
Both mechanisms add complexity that may exceed the value of the
problem; revisit only if lost-fd incidents appear in practice.

## License

This project is licensed under the MIT License. See [`LICENSE.md`](LICENSE.md) for the full text.

## Contributing

Contributions are welcome. Please read [`CONTRIBUTORS.md`](CONTRIBUTORS.md) for the contribution process, coding conventions, and review requirements. All changes that affect audit or changelog policy must also be reflected in [`AGENT_POLICY.md`](AGENT_POLICY.md).

## Security

To report a security issue, see [`SECURITY.md`](SECURITY.md).

## Related documents

- [`AGENTS.md`](AGENTS.md) — normative review criteria and auditor instructions
- [`AGENT_POLICY.md`](AGENT_POLICY.md) — policy matrix and changelog for the control loop
- [`FORMATTING.md`](FORMATTING.md) — emission formats for annotations, remediations, and reports
- [`CHANGELOG.md`](CHANGELOG.md) — library change history
