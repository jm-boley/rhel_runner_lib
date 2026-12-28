# AGENTS.md

Normative review criteria and auditor instructions for the core library
and companion runners.  All code reviews (human or agent) must apply this
checklist.  Failure of any item is a compliance defect.

## SysGov compliance criteria

This library is written to be reviewed against the following RHEL
SysGov-aligned requirements.

### 1. Exit-code contract
- All error paths use sysexits.h codes (64–78) exposed via SYSEXITS.
- Predicate helpers use only PRED_RCS (0/1/2).
- No bare exit 1 or undocumented numeric codes.
- EX_OSERR, EX_IOERR, EX_NOPERM and EX_SOFTWARE are used in predicates for auditability of failure modes.
- EX_USAGE and EX_CONFIG are used in predicates for API contract violations for auditability of regressed user code.
- PRED_RCS[EXT_FAILURE] is used only when no EX_* failure mode can be reliably established.

### 2. Termination policy
- Only die() or an explicit exit after a DIE_ON_* test may terminate.
- log() / log_multiline() never exit on FATAL.
- DIE_ON_* flags default to enabled and are honored on every path.

### 3. Privilege
- Library aborts with EX_NOPERM if EUID==0 or id -u reports 0.
- SUDO_UID / SUDO_USER rejected unless ALLOW_ROOT_LIBRARY=1 (unsupported escape hatch).

### 4. Preamble integrity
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

### 5. Path safety
- All external paths pass through validate_path.
- Resolution to / or SYS_FORBIDDEN_DIRS is rejected (EX_NOPERM).
- $HOME allow-list enforced unless an explicit relaxation option is supplied.
- realpath diagnostics matched under LC_ALL=C; unrecognized messages yield EX_SOFTWARE.

### 6. Coreutils portability
- Startup probe sets readonly NONGLIBC_COREUTILS.
- Extra safety nets (ancestor walk, dangling-symlink rejection in lib_validation.sh > validate_path(), etc.) activate only when the flag is set.
- Nets address known BusyBox/musl divergences only; no claim of safety on arbitrary non-glibc environments.

### 7. Shell-option contract
- Library requires set -u and set -o pipefail from the caller.
- Any function that inspects a possibly-unset nameref locally relaxes nounset and restores it before return or log/die (see item 12).

### 8. Logging integrity
- Primary write failure falls back to stderr then echo.
- Fallback itself cannot abort the shell.
- Re-entrancy guard present in the write path.
- No untrusted data reaches a log message without %q quoting or an equivalent sanitizing step.

### 9. Resource bounds
- Preamble and library load path perform only constant-time, constant-memory operations.
- No helper is introduced that can itself exhaust host resources.
- Temporary fds created by zerodisk_* are unlinked and ≥ 3; 0–2 are never accepted or closed.

### 10. Bootstrap
- Library cannot locate itself.
- Directory resolution and initial source are performed solely by the sourcing runner's preamble, which emits only documented sysexits codes.

### 11. Auditability
- Every failure path logs a diagnostic before returning or exiting.
- Diagnostics are stable under LC_ALL=C where external tools are involved.

### 12. Bash 4.4 compatibility and nounset-safe access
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

## Audit and Remediation

Process and staging controls that separate assessment from maintenance. These rules are binding for all agents.

### Checklist
- Assessment stage is read-only with respect to live source files under `src/`.
- All review annotations are written to `REVIEWS.md` before any live source is modified.
- Proposed changes (diffs or full-file copies) may be written only under `.tmp/` (or a designated `proposed/` directory) during assessment.
- The presence of a `.tmp/` backup for a source file constitutes an exclusive lock; no second agent may modify that file while the lock exists.
- Update / maintenance stage may begin only after:
  - every in-scope file has a completed review annotation, and
  - the project administrator has explicitly approved the proposed changes.
- An agent must not infer approval; approval must be stated by the administrator.
- The modifying agent must not remove the `.tmp` backup until the administrator has confirmed that the applied changes are accepted.
- Any bulk rewrite of `REVIEWS.md` or `CHANGELOG.md` is a procedural exception and must be noted as such.

### Review parameters (AU-6)
- Code audits are performed at each commit and are scoped to the updated code.
- Findings are reported to the project administrator.
- Human-readable reports are generated on a daily or weekly cadence (or on explicit user request) rather than per commit, to avoid sparse single-item reports.
- “Unusual” activity (the AU-6 organization-defined parameter) includes, at minimum:
  - A commit that modifies live sources under `src/` without a corresponding assessment-stage report and administrator approval.
  - An agent that removes or rewrites history in `REVIEWS.md` or `CHANGELOG.md`.
  - A change to `AGENTS.md` or `AGENT_POLICY.md` that is not itself recorded as a policy delta and reviewed.
  - Presence of a `.tmp` lock that is removed before administrator confirmation.
  - Introduction of a new external command, `eval`, or unquoted expansion on external data without an accompanying checklist citation.
  - An agent-generated review annotation that claims “no defects” while a required report is missing.
- Human-generated annotations are not classified as unusual solely for lack of an immediate report; they must be incorporated into the next agent-produced report.

### Human review hand-off
- A human reviewer performs only assessment-phase actions: identify the regression or non-conformity and state the recommended remediation.
- The human then submits the finding to the agent on watch.
- The agent on watch generates the `REVIEWS.md` annotation (with review item ID) and includes the item in the next scheduled or on-request report.
- The remainder of the two-phase process is unchanged.

### Review item IDs and REMEDIATIONS.md
- Every `REVIEWS.md` annotation receives a stable review item ID of the form `R-YYYYMMDD-NNN` (date of the annotation plus a zero-padded sequence number for that day).
- `REMEDIATIONS.md` is the append-only companion that records closure of review items.
- Each remediation entry cites the review item ID, the disposition closed, the commit or patch that implemented the change, and the date/actor.
- Periodic and on-request reports must distinguish open versus closed items and cross-reference `REVIEWS.md` IDs with the corresponding `REMEDIATIONS.md` entries.

### Policy-document re-validation
- `AGENTS.md` and `AGENT_POLICY.md` are re-validated at least annually, or whenever either document is changed.
- Any update to `AGENT_POLICY.md` (including control-matrix or “under review” changes) must be reviewed by both an agent and the project administrator against the regimens and control IDs touched by the revision before the update is accepted.

### AGENT_POLICY.md section rules
Agents must follow these rules when modifying `AGENT_POLICY.md`:

- **Current agent policy schema** remains at the top and is the live control matrix. Update the matrix in place when a policy item becomes normative.
- **Current policy deltas** (or “Working revision deltas”) holds in-progress changes for the next version bump. Format each item as:
  ```
  - [add|modify|remove] <delta text>
  ```
  Keep the list empty (`- <empty>`) when no working deltas exist.
- **Changelog** is append-only and follows Keep a Changelog. On a version bump:
  - Move the contents of the working-deltas list into the appropriate Added / Changed / Removed subsections of the new version heading.
  - Reset the working-deltas list to `- <empty>`.
- **Under review** is a top-level section independent of any version. Add candidate items there; promote them to the control matrix (and a working delta) only when they become normative.
- Do not rewrite earlier changelog entries.

### Report requirements
- Reports are written as Markdown and filed under a project `reports/` directory.
- Reports include both open audit items (REVIEWS.md only) and closed remediations (REVIEWS.md items referenced by REMEDIATIONS.md items) filed since the last report cycle.
- Any open audit items from previous report cycles that have not been closed carry over to the new cycle.
- Filename format: `<code|policy>_<%Y-%m-%dT%H%M%S>_<agent-id>.md` (timestamp in UTC).
- Required sections:
  - **Preamble** — agent ID, date, review start and finish timestamps, project version, and a brief statement of the nature of the reported items (new commit audits, maintenance regressions, discovered compliance violations, etc).
  - **Executive review summary** — concise brief of the audit results and recommended or taken actions.
  - **Passed audits** - list of audits that passed with no required remediations. Code and policy entries follow divergent specifications:
    - Code audits: Each entry references the REVIEWS.md item ID, reviewed function or code section, lists the compliance controls (AGENTS.md checklist items and AGENT_POLICY.md policy-matrix IDs) satisfied and gives a brief summary of concerns addressed.
    - Policy audits: Each entry references the REVIEWS.md item ID, reviewed checklist item and its section, lists the AGENT_POLICY.md policy matrix item applied and gives a brief summary of concerns addressed.
  - **Open issues** — exhaustive breakdown of failed audits lacking documented remediations. Code and policy entries follow divergent specifications:
    - Code audits: Entries are organized into 3-4 subsection paragraphs. Each entry cites the REVIEWS.md item ID, names the function or code section and lists the compliance controls applied (AGENTS.md checklist items and AGENT_POLICY.md policy-matrix IDs) in a header subsection. Entries also include a snapshot of the participating code segment with source-file line numbers in the following subsection, a brief explanation of the regulatory violation in the next subsection and an assessment of likely failure paths/vulnerabilities to calling code in the last. When several entries share the same code segment, extract the segment to a figure and reference it.
    - Policy audits: Entries are organized into 3 subsection paragraphs. Each entry cites the REVIEWS.md item ID, names the section and checklist item under review and lists the AGENT_POLICY.md policy matrix item applied in the header, shows the checklist item that failed with a brief explanation of the regulatory violation in the second subsection and provides an analysis of policy drift and its implications in the last subsection. When a checklist item violates several controls, extract the checklist item to a figure and reference it.
  - **Closed issues** — review of failed audits with documented remediations. Code and policy entries follow divergent specifications:
    - Code audits: Entries are organized into 2-3 subsection paragraphs. Each entry cites the REVIEWS.md item ID, names the function or code section and lists the compliance controls applied (AGENTS.md checklist items and AGENT_POLICY.md policy-matrix IDs) in a header subsection. Entries include a recap of the original defect in the following subsection with before and after snapshots of the participating code segment (source-file line numbers included) in the final subsection. When several entries share the same before-after snapshots, extract it to a figure and reference it.
    - Policy audits: Entries are organized into 2-3 subsection paragraphs. Each entry cites the REVIEWS.md item ID, names the section and checklist item under review and lists the AGENT_POLICY.md policy matrix item that applied during the originating audit in the first subsection, briefly recaps the original findings in the second subsection, explains the corrections applied with before and after snapshots and states whether the original checklist item is now satisfied, still residual risk, or requires further action in the third. When a checklist item before and after snapshot is shared by several entries, extract it to a figure and reference it.
  - **Recommended remediations** — companion to Open issues; recommended actions for each failed item on a per-item basis.
- Every Open or Closed entry must match a REVIEWS.md disposition (defect or residual risk), and when closed match a corresponding REMEDIATIONS.md entry.
- Report generation occurs during the assessment stage and does not modify live sources under `src/`.

### Procedure summary
1. **Assessment**  
   Examine sources, append findings to `REVIEWS.md`, and (optionally) stage proposed patches under `.tmp/`. Do not edit live sources.
2. **Approval**  
   Wait for explicit administrator acceptance of the review and the proposed changes.
3. **Update**  
   Apply only the approved changes to live sources, update `CHANGELOG.md` if required, and retain the `.tmp` backup until the administrator confirms the result.

Any modification of a source code file under `src/` must begin with a temporary, timestamped backup.

### Backup rules
- Before the first edit to a file, copy it to `.tmp/` with a timestamp suffix:
  ```
  cp -- src/FILENAME.sh .tmp/FILENAME.sh.YYYYMMDDTHHMMSSZ
  ```
- The presence of any `.tmp/FILENAME.sh.*` file constitutes a lock on that source file.
- Only one agent may hold the lock. If a backup already exists, do not proceed; report the conflict.
- The modifying agent must not remove the backup until the project administrator has reviewed and accepted the changes.
- After acceptance, the administrator (or an agent acting under explicit instruction) may remove the backup.

### Multi-agent note
A backup is both a recovery point and a lock. Agents must treat an existing backup as exclusive ownership by another agent or by a pending human review.

- Treat this document as the normative checklist.
- When reviewing externally to the originating repository, auditing must include all points under item 4 (Preamble integrity). Auditing of core and companion library file functions is at the operator's discretion.
- For each numbered item, cite the concrete code location(s) that satisfy or violate it.
- Flag any new external command, any use of eval/unquoted expansion on external data, any path not passed through validate_path, and any exit that bypasses die() or a DIE_ON_* test.
- Do not accept “works on GNU” as sufficient when NONGLIBC_COREUTILS nets exist; verify the nets are reachable and correct.
- Report residual risk (for example reliance on C-locale strings) explicitly rather than marking the item passed by implication.
- Absence of item 4 (Preamble integrity) from this document should be flagged as a contract defect and security liability.
- A Bash 4.4 access compatibility hazard should be considered a regression, and the compatible access pattern noted in the corresponding annotation.
- Analyze any library function returning PRED_RCS[EXT_FAILURE]; if a disambiguating diagnostic path is available, the function review should fail with a summary of the available diagnostic options in the annotation.

## Review annotation format

When recording findings, append them to REVIEWS.md (the canonical compliance-review log).

### Organizational rules
- Create a new root heading for each calendar day, even if the library version has not changed:
  ```
  ## [version] - YYYY-MM-DD
  ```
- Under that day heading, group all findings for a given source file under a single sub-heading:
  ```
  ### [filename.sh]
  ```
- Do not create additional file sub-headings for subsequent changes to the same file on the same day; append new bullets under the existing file heading.
- Append only; do not rewrite earlier entries.
- Do not place review annotations in CHANGELOG.md.

### Bullet format
```
- (%H:%M:%S.%z, <agent-id>) <function_id>: <finding or disposition>
```
Each annotation must end with an explicit disposition:
- **satisfied** — the checklist item holds for the examined code;
- **defect** — the item fails; the annotation must include a brief mitigation or remediation note;
- **residual risk** — the item cannot be fully satisfied (for example, examine-only assessment or known BusyBox limitation); the residual risk must be stated.

### Example
```
## [0.1.2] - 2026-12-26

### [0-core.sh]
- (21:12:00.000-0600, grok-4.7) require: additional load-time built-in checks added.
- (22:20:00.000-0600, grok-4.7) require: docbox and --allow-empty contract updated. No defects.
```

## CHANGELOG.md updates

Changelog updates are performed only after a finalized version of the code under review (or otherwise under discussion) has been agreed upon by the user.

### Instructions
- Do not modify CHANGELOG.md during active review or discussion.
- Update only when the user explicitly confirms a version is final or requests a changelog entry.
- Follow the Keep a Changelog format already present in the file.
- For an existing version that is still under active change, update the date on its heading to the current day rather than creating a new heading.
- Add new bullets under the appropriate subsection (Added, Changed, Fixed, Removed, Security, Deprecated).
- Create a new version heading only when the user explicitly bumps the version.
- Write concise, user-facing descriptions. Do not include review annotations or agent-specific notes in the changelog itself.
- Preserve existing entries; append only (except for the date bump on an active version heading).

### Example entry
```
## [0.1.2] - 2026-12-26

### Added
- Load-time verification of required POSIX/bash built-ins.

### Changed
- require() now screens dependency names and treats zero arguments as a usage error by default (--allow-empty opt-in).
```
