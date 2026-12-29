# AGENTS.md

Normative review criteria and auditor instructions for the core library
and companion runners. All code reviews (human or agent) must apply this
checklist. Failure of any item is a compliance defect.

## SysGov Compliance Criteria

This library is written to be reviewed against the following RHEL
SysGov-aligned requirements.

### 1. Exit-code Contract
- All error paths use sysexits.h codes (64–78) exposed via SYSEXITS.
- Predicate helpers use only PRED_RCS (0/1/3).
- No bare exit 1 or undocumented numeric codes.
- EX_OSERR, EX_IOERR, EX_NOPERM and EX_SOFTWARE are used in predicates for auditability of failure modes.
- EX_USAGE and EX_CONFIG are used in predicates for API contract violations for auditability of regressed user code.
- PRED_RCS[EXT_FAILURE] is used only when no EX_* failure mode can be reliably established.

### 2. Termination Policy
- Only die() or an explicit exit after a DIE_ON_* test may terminate.
- log() / log_multiline() never exit on FATAL.
- DIE_ON_* flags default to enabled and are honored on every path.

### 3. Privilege
- Library aborts with EX_NOPERM if EUID==0 or id -u reports 0.
- SUDO_UID / SUDO_USER rejected unless ALLOW_ROOT_LIBRARY=1 (unsupported escape hatch).

### 4. Preamble Integrity
- lib_core.sh is the sole supported entry point and must be sourced before any other library file.
- On load, lib_core.sh performs and enforces all of the following (absence of any check is a defect):
  - critical shell variables present and non-empty (PATH, HOME, and any others the library documents as required);
  - EUID / id -u / SUDO_* privilege gate (item 3);
  - set -u and set -o pipefail already enabled (item 6);
  - coreutils flavor probe and NONGLIBC_COREUTILS flag;
  - verification that required POSIX and bash built-ins are present and functional (at minimum: command, type, printf, read, mapfile, local, and the [[ ]] compound command). A minimal or “pure POSIX” bash that has disabled or omitted any of these is rejected;
  - require() verification of every external utility the library itself invokes.
- Every subsequent library file begins with a preamble guard that aborts unless _LIB_CORE_SOURCED is set and non-empty. Absence of that guard is a defect.
- Failure of any load-time check must exit with a documented sysexits code before any function definitions are executed.

### 5. Path Safety
- All external paths pass through validate_path.
- Resolution to / or SYS_FORBIDDEN_DIRS is rejected (EX_NOPERM).
- $HOME allow-list enforced unless an explicit relaxation option is supplied.
- realpath diagnostics matched under LC_ALL=C; unrecognized messages yield EX_SOFTWARE.

### 6. Coreutils Portability
- Startup probe sets readonly NONGLIBC_COREUTILS.
- Extra safety nets (ancestor walk, dangling-symlink rejection in lib_validation.sh > validate_path(), etc.) activate only when the flag is set.
- Nets address known BusyBox/musl divergences only; no claim of safety on arbitrary non-glibc environments.

### 7. Shell-option Contract
- Library requires set -u and set -o pipefail from the caller.
- Any function that inspects a possibly-unset nameref locally relaxes nounset and restores it before return or log/die (see item 12).

### 8. Logging Integrity
- Primary write failure falls back to stderr then echo.
- Fallback itself cannot abort the shell.
- Re-entrancy guard present in the write path.
- No untrusted data reaches a log message without %q quoting or an equivalent sanitizing step.

### 9. Resource Bounds
- Preamble and library load path perform only constant-time, constant-memory operations.
- No helper is introduced that can itself exhaust host resources.
- Temporary fds created by zerodisk_* are unlinked and ≥ 3; 0–2 are never accepted or closed.

### 10. Bootstrap
- Library cannot locate itself.
- Directory resolution and initial source are performed solely by the sourcing runner's preamble, which emits only documented sysexits codes.

### 11. Auditability
- Every failure path logs a diagnostic before returning or exiting.
- Diagnostics are stable under LC_ALL=C where external tools are involved.

### 12. Bash 4.4 Compatibility and Nounset-safe Access
- Target runtime is Bash ≥ 4.4. Constructs that are legal under 5.0+ but abort under 4.4 + nounset are prohibited.
- Known 4.4 hazards that must be guarded:
  - expansion of an empty indexed or associative array
  - lookup of an unset associative-array key
  - nameref bound to an unset variable
  - ${array[@]} / ${array[*]} when the array may be empty
  - access to $1…$n when $# may be 0
- Any function that performs one of the above accesses must locally relax nounset (set +u) immediately before the access and restore it (set -u) immediately afterward, before any return, log, or die.
- Direct expansion of "$@" (or "$*") is forbidden when $# may be 0. Guard with an explicit (($# == 0)) test (or equivalent) before any such expansion.
- Associative-array keys derived from external input must be screened for emptiness and for characters that are special to the expansion (at minimum: newline, NUL, and “=”) before use. Screening is best-effort; failure to screen is a defect.
- Cross-reference: item 7.

## General Review Considerations

- Treat this document as the normative checklist.
- When reviewing externally to the originating repository, auditing must include all points under item 4 (Preamble integrity). Auditing of core and companion library file functions is at the operator's discretion.
- For each numbered item, cite the concrete code location(s) that satisfy or violate it.
- Flag any new external command, any use of eval/unquoted expansion on external data, any path not passed through validate_path, and any exit that bypasses die() or a DIE_ON_* test.
- Do not accept “works on GNU” as sufficient when NONGLIBC_COREUTILS nets exist; verify the nets are reachable and correct.
- Report residual risk (for example reliance on C-locale strings) explicitly rather than marking the item passed by implication.
- Absence of item 4 (Preamble integrity) from this document should be flagged as a contract defect and security liability.
- A Bash 4.4 access compatibility hazard should be considered a regression, and the compatible access pattern noted in the corresponding annotation.
- Analyze any library function returning PRED_RCS[EXT_FAILURE]; if a disambiguating diagnostic path is available, the function review should fail with a summary of the available diagnostic options in the annotation.

## Audit and Remediation

Process and staging controls that separate assessment from maintenance. These rules are binding for all agents.

At the beginning of every new session an agent must confirm to the administrator, before any assessment or other work:  
“AGENTS.md and FORMATTING.md have been read/re-read in full for this session. Ready for assessment only.”  
Proceeding without this confirmation is treated as unusual activity (process-bypass).

### Checklist
- Assessment stage is read-only with respect to live source files under `src/`.
- All review annotations are written to `auditing/REVIEWS.md` before any live source is modified.
- Proposed changes (diffs or full-file copies) may be written only under `.tmp/` (or a designated `proposed/` directory) during assessment.
- The presence of a `.tmp/` backup for a source file constitutes an exclusive lock; no second agent may modify that file while the lock exists.
- Approved changes are written to `auditing/REMEDIATIONS.md` before the update / maintenance stage begins.
- Update / maintenance stage may begin only after:
  - every in-scope file has a completed review annotation, and
  - the project administrator has explicitly approved the proposed changes.
- An agent must not infer approval; approval must be stated by the administrator.
- The modifying agent must not remove the `.tmp` backup until the administrator has confirmed that the applied changes are accepted.
- Any bulk rewrite of `auditing/REVIEWS.md`, `auditing/REMEDIATIONS.md` or `CHANGELOG.md` is a procedural exception and must be noted as such.
- When an administrator request is ambiguous with respect to scope, files, changes, or whether approval for the update stage has been given, the agent must request clarification and must not proceed.
- Before beginning the update/maintenance stage the agent must restate the planned actions (files in scope, specific changes, review-item IDs that will be closed, whether a `.tmp` lock will be taken) and obtain explicit administrator confirmation of that restatement.
- An agent must not infer either the meaning of an ambiguous request or approval to proceed.

### Procedure Summary
1. **Assessment**  
   Examine sources, append findings to `auditing/REVIEWS.md`, and (optionally) stage proposed patches under `.tmp/`. Do not edit live sources.
2. **Approval**  
   Wait for explicit administrator acceptance of the review and the proposed changes.
3. **Update**  
   Write the corresponding entry to `auditing/REMEDIATIONS.md` for each approved defect or residual risk, apply only the approved changes to live sources, update `CHANGELOG.md` if required, and retain the `.tmp` backup until the administrator confirms the result.

Any modification of a source code file under `src/` must begin with a temporary, timestamped backup.

### Backup Rules
- Before the first edit to a file, copy it to `.tmp/` with a timestamp suffix:
  ```
  cp -- src/FILENAME.sh .tmp/FILENAME.sh.YYYYMMDDTHHMMSSZ
  ```
- The presence of any `.tmp/FILENAME.sh.*` file constitutes a lock on that source file.
- Only one agent may hold the lock. If a backup already exists, do not proceed; report the conflict.
- The modifying agent must not remove the backup until the project administrator has reviewed and accepted the changes.
- After acceptance, the administrator (or an agent acting under explicit instruction) may remove the backup.
- The `.tmp/` backup is a temporary, non-persistent lock. It must never be committed, staged for a pull request, or otherwise land in the repository. After the administrator confirms acceptance of the applied changes, the lock is removed from the workspace and is not retained in version control.

### Multi-agent Note
A backup is both a recovery point and a lock. Agents must treat an existing backup as exclusive ownership by another agent or by a pending human review.

### Generated Documentation Advisory
Formatting of annotations, remediations, and human-readable reports is defined in FORMATTING.md. Read that file before emitting any of those artifacts. Human-readable report generation is a supplemental activity that incorporates review and remediation artifacts to support administrative decision-making. It is detailed below.

### Review Parameters (AU-6)
- Code audits are performed:
  1. At each commit, scoped to the updated code.
  2. Upon administrator request, with review scope set by the administrator.
- Audit results are communicated to the project administrator:
  1. Upon completion of an administrator-requested audit, via the agent on watch.
  2. Upon administrator request, via the agent on watch.
  3. During human-readable report generation cycles.
- SysGov compliance review procedure:
  - Code is evaluated in two passes:
    1. Isolated per function / global code section (guards, preamble, global declarations).
    2. Per function internal dependency graph (globals, other library functions).
  - Per function reviews examine internal safety and compliance.
  - Internal dependency graph reviews examine direct and side-band interactions via modified globals and return code handling with safety and compliance implications.
  - An optional, unsafe parallel function interactions pass may be requested by the administrator, with the following caveats:
    1. Parallel interactions via shared mutable state are best examined by tests or by explicit residual-risk annotation
    2. Static review of this class must not be reported as a defect without a concrete failing scenario.
  - A function documentation review is performed after the code review passes for
    1. Accuracy.
    2. RHEL SysGov documentation standards alignment.
    3. Library API contract standards conformance.
  - Documentation review is normative; defects are written to `auditing/REVIEWS.md` and reported.
- “Unusual” activity (the AU-6 organization-defined parameter) includes, at minimum:
  1. A commit that modifies live sources under `src/` without a corresponding assessment-stage report and administrator approval.
  2. An agent that removes or rewrites history in `auditing/REVIEWS.md`, `auditing/REMEDIATIONS.md` or `CHANGELOG.md`.
  3. A change to `AGENTS.md` or `AGENT_POLICY.md` that is not itself recorded as a policy delta and reviewed.
  4. Presence of a `.tmp` lock that is removed before administrator confirmation.
  5. Introduction of a new external command, `eval`, or unquoted expansion on external data without an accompanying checklist citation.
  6. An agent-generated review annotation that claims “no defects” while the item has not been incorporated into a subsequent report cycle.
- Human-generated annotations are not classified as unusual solely for lack of an immediate report; they must be incorporated into the next agent-produced report.

### Human Review Hand-off
- A human reviewer performs only assessment-phase actions: identify the regression or non-conformity and state the recommended remediation.
- The human then submits the finding to the agent on watch.
- The agent on watch generates the `auditing/REVIEWS.md` annotation (with review item ID) and includes the item in the next scheduled or on-request report.
- The remainder of the two-phase process is unchanged.

### Remediation Parameters
- Remediation entries are created in `auditing/REMEDIATIONS.md` only after the project administrator has approved the corresponding code change.
- Each entry must cite the review item ID (`R-YYYYMMDD-NNN`) of the defect or residual risk being closed, the disposition closed, the commit or patch that implemented the change, and the date/actor.
- Remediation results are communicated to the project administrator:
  1. Upon completion of an administrator-approved update, by the agent on watch.
  2. Upon explicit administrator request, via the agent on watch.
  3. During human-readable report generation cycles (Closed issues section).
- In cases 1 and 2, reporting is constrained to the remediations that fall within the scope set by the administrator.
- A remediation entry may not be created for an item that lacks a prior `auditing/REVIEWS.md` annotation with disposition “defect” or “residual risk.”
- Human-generated remediation notes follow the same hand-off rule as review findings: the human supplies the assessment-phase description and the agent on watch writes the `auditing/REMEDIATIONS.md` entry.

### Review Item IDs and Remediation Item ID Referencing
- Every `auditing/REVIEWS.md` annotation receives a stable review item ID of the form `R-YYYYMMDD-NNN` (date of the annotation plus a zero-padded sequence number for that day).
- `auditing/REMEDIATIONS.md` is the append-only companion that records closure of review items.
- Each remediation entry cites the review item ID, the disposition closed, the commit or patch that implemented the change, and the date/actor.
- Periodic and on-request reports must distinguish open versus closed items and cross-reference `auditing/REVIEWS.md` IDs with the corresponding `auditing/REMEDIATIONS.md` entries.

### Human-readable Reporting Parameters
- Human-readable reports are generated on a three-day cadence (or on explicit user request) rather than per commit, to avoid sparse single-item reports.
- Reports are written as Markdown and filed under a project `reports/` directory.
- Reports include both open audit items (`auditing/REVIEWS.md` only) and closed remediations (`auditing/REVIEWS.md` items referenced by `auditing/REMEDIATIONS.md` items) filed since the last report cycle.
- Any open audit items from previous report cycles that have not been closed carry over to the new cycle.
- Code audits and policy audits are filed separately; if both are present in a report cycle then create separate files for each.

### Policy-document Re-validation
- `AGENTS.md` and `AGENT_POLICY.md` are re-validated at least annually, or whenever either document is changed.
- Any update to `AGENT_POLICY.md` (including control-matrix or “under review” changes) must be reviewed by both an agent and the project administrator against the regimens and control IDs touched by the revision before the update is accepted.
- Consult FORMATTING.md for AGENT_POLICY.md update requirements.
## Agent interactions logging

Process controls that produce an auditable record of instructions and the actions taken in response. These rules are binding for all agents.

- Interaction types that must be logged:
  - agent-administrator (instructions, approvals, clarifications, or other directives issued by the administrator to any agent)
  - agent-to-agent (instructions issued by any agent, including the agent on watch, to another agent)
- Triggers:
  - Request: an inbound instruction, approval, clarification, or other directive.
  - Action: any subsequent tool call, file write, branch/PR operation, or other side-effect performed as a result of a request.
  Each request and each action is recorded as a separate event.
- Identity: the emitting agent’s runtime identity supplies `<agent_id>`. The counterpart (`<admin_id>` or `<agent_id>`) is taken from the authenticated session context, not free-form text. Spoofing of either identity is a defect.
- Sensitivity: all secrets, tokens, or credentials must be redacted from every log entry before it is written.
- Update and rotation: interactions logs are append-only and follow the same update procedure and rotation rules defined for `auditing/REVIEWS.md` and `auditing/REMEDIATIONS.md` (see FORMATTING.md).
- Logging-path failure (provisional hybrid protocol, under ongoing review):
  - Request-summary events: best-effort. On failure, fall back to stderr (or a workspace-local fallback) and continue.
  - Action events that mutate repository state: hard stop. Refuse the action and exit with a documented sysexits code unless the administrator has explicitly waived logging for that session.
  - Failure of the log path is itself reported to stderr and treated as unusual activity.
- Unusual activity (AU-6) additionally includes: any agent (including the agent on watch) that issues an instruction, or any agent that acts on an instruction, without a corresponding interactions-log entry.

Formatting of interactions-log entries is defined in FORMATTING.md. Read that file before emitting any interactions-log artifact.
