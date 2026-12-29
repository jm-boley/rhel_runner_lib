# FORMATTING.md

Normative formatting instructions for the core library and companion runners. All formatting must follow the checklists and instructions under the relevant sections. Failure of any auditor (human or agent) to comply with these standards is a policy violation.

## Common Parameters Recap

These values are normative. Consult them before emitting any annotation, remediation, or report.

- **Audit file paths:** `auditing/REVIEWS.md`, `auditing/REMEDIATIONS.md`
- **Report directory:** `reports/`
- **Review item ID format:** `R-YYYYMMDD-NNN` (annotation date + zero-padded sequence for that day)
- **Report filename format:** `<code|policy>_<%Y-%m-%dT%H%M%S>_<agent-id>.md` (UTC)
- **Report cadence:** three-day cycle, or on explicit administrator request
- **Human hand-off:** human supplies assessment-phase finding; agent on watch writes the annotation and includes it in the next report cycle

## Review and Remediation File Rotation Standards

All persistent files must follow lightweight RHEL `logrotate`-style naming and size-threshold conventions. Paths are relative to the project root.

- **Location & Extension:** Write active files to `auditing/REVIEWS.md` and `auditing/REMEDIATIONS.md`.
- **Rotation Threshold:** Rotate when the active file reaches **1 MiB (`1M`)**.
- **Naming Sequence:** Use zero-padded or sequential numeric suffixes matching GNU `logrotate` defaults:
  - Active file: `<name>.md`
  - Previous rotation: `<name>.md.1`
  - Archived rotations: `<name>.md.2.gz` through `<name>.md.<N>.gz`
- **Retention & Compression:** Retain **5** rotated archives (`rotate 5`) and compress archives (`compress`) using `gzip`.
- **File Handling:** Agents open the active file, append, and close. No daemon-style reopen or signal handling is required.
- **Timestamps:** Never embed timestamps in the active filename; timestamps belong inside the review and remediation entries (ISO-8601 UTC). 

## AGENT_POLICY.md Section Rules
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

## Review and Remediation Annotation Formats and Reporting

When recording findings, append them to `auditing/REVIEWS.md` (the canonical compliance-review log). Append approved remediations records to `auditing/REMEDIATIONS.md`.

### Organizational Rules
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

### Review Bullet Format
```
- (%H:%M:%S.%z, <agent-id>) <function_id / section_id:checklist_item_id>: <finding or disposition>
```
Each annotation must end with an explicit disposition:
- **satisfied** — The checklist item holds for the examined code (code audit), or the checklist item complies with policy matrix controls (policy audit).
- **defect** — The item fails; the annotation must include a brief mitigation or remediation note.
- **residual risk** — Code audit only; the item cannot be fully satisfied (for example, examine-only assessment or known BusyBox limitation). The residual risk must be stated.

#### Example
```
## [0.1.2] - 2026-12-26

### [0-core.sh]
- (21:12:00.000-0600, grok-4.7) require: additional load-time built-in checks added.
- (22:20:00.000-0600, grok-4.7) require: docbox and --allow-empty contract updated. No defects.
```

### Remediation Bullet Format
```
- (%H:%M:%S.%z, <agent-id>) <function_id>: <approved defect resolution method and final disposition>
```
Each annotation must end with an explicit disposition:
- **resolved** — The resolution fully addresses the defect originally identified via the checklist item
- **residual risk** — Code audit only; the resolution method cannot fully address the defect
- **needs review** — Policy audit only; the resolution method only partially addresses drift or potentially conflicts with other policy matrix controls

#### Example
```
## [0.1.2] - 2026-12-27

### [0-core.sh]
- (15:30:00.000-0600, grok-4.7) require: added zero-argument guard and --allow-empty opt-in (R-20261226-001). Resolved.
- (16:45:00.000-0600, grok-4.7) log: retained echo fallback under memory pressure (R-20261226-003). Residual risk: fallback may still fail under extreme OOM; documented.
```

### Report Formatting
- Filename format: `<code|policy>_<%Y-%m-%dT%H%M%S>_<agent-id>.md` (timestamp in UTC).
- Required sections:
  - **Preamble** — agent ID, date, review start and finish timestamps, project version, and a brief statement of the nature of the reported items (new commit audits, maintenance regressions, discovered compliance violations, etc).
  - **Executive Review Summary** — concise brief of the audit results and recommended or taken actions.
  - **Passed Audits** - list of audits that passed with no required remediations. Code and policy entries follow divergent specifications:
    - Code audits: Each entry references the REVIEWS.md item ID, reviewed function or code section, lists the compliance controls (AGENTS.md checklist items and AGENT_POLICY.md policy-matrix IDs) satisfied and gives a brief summary of concerns addressed.
    - Policy audits: Each entry references the REVIEWS.md item ID, reviewed checklist item and its section, lists the AGENT_POLICY.md policy matrix item applied and gives a brief summary of concerns addressed.
  - **Open Issues** — exhaustive breakdown of failed audits lacking documented remediations. Code and policy entries follow divergent specifications:
    - Code audits: Entries are organized into 3-4 subsection paragraphs. Each entry cites the REVIEWS.md item ID, names the function or code section and lists the compliance controls applied (AGENTS.md checklist items and AGENT_POLICY.md policy-matrix IDs) in a header subsection. Entries also include a snapshot of the participating code segment with source-file line numbers in the following subsection, a brief explanation of the regulatory violation in the next subsection and an assessment of likely failure paths/vulnerabilities to calling code in the last. When several entries share the same code segment, extract the segment to a figure and reference it.
    - Policy audits: Entries are organized into 3 subsection paragraphs. Each entry cites the REVIEWS.md item ID, names the section and checklist item under review and lists the AGENT_POLICY.md policy matrix item applied in the header, shows the checklist item that failed with a brief explanation of the regulatory violation in the second subsection and provides an analysis of policy drift and its implications in the last subsection. When a checklist item violates several controls, extract the checklist item to a figure and reference it.
  - **Closed Issues** — review of failed audits with documented remediations. Code and policy entries follow divergent specifications:
    - Code audits: Entries are organized into 2-3 subsection paragraphs. Each entry cites the REVIEWS.md item ID, names the function or code section and lists the compliance controls applied (AGENTS.md checklist items and AGENT_POLICY.md policy-matrix IDs) in a header subsection. Entries include a recap of the original defect in the following subsection with before and after snapshots of the participating code segment (source-file line numbers included) in the final subsection. When several entries share the same before-after snapshots, extract it to a figure and reference it.
    - Policy audits: Entries are organized into 2-3 subsection paragraphs. Each entry cites the REVIEWS.md item ID, names the section and checklist item under review and lists the AGENT_POLICY.md policy matrix item that applied during the originating audit in the first subsection, briefly recaps the original findings in the second subsection, explains the corrections applied with before and after snapshots and states whether the original checklist item is now satisfied, still residual risk, or requires further action in the third. When a checklist item before and after snapshot is shared by several entries, extract it to a figure and reference it.
  - **Recommended Actions** — companion to Open issues; recommended actions for each failed item on a per-item basis.
- Every Open or Closed entry must match a REVIEWS.md disposition (defect or residual risk), and when closed match a corresponding REMEDIATIONS.md entry.
- Report generation occurs during the assessment stage and does not modify live sources under `src/`.

## CHANGELOG.md Updates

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

### Example Entry
```
## [0.1.2] - 2026-12-26

### Added
- Load-time verification of required POSIX/bash built-ins.

### Changed
- require() now screens dependency names and treats zero arguments as a usage error by default (--allow-empty opt-in).
```


## Interactions logging formatting

Normative format for entries written to the interactions log under `logs/`.

- Log location: `logs/interactions.log` (active file). Rotation follows the same rules as `auditing/REVIEWS.md` (1 MiB threshold, retain 5 compressed archives).
- Identity field: `(<agent_id>:<admin_id/agent_id>)` where both values are taken from authenticated runtime/session context.
- Event types (separate events):
  - Request summary
  - Action taken
- Required fields on every entry (RHEL-aligned, `LC_ALL=C` stable):
  - timestamp (ISO-8601 with timezone)
  - identity pair
  - event type (`request` or `action`)
  - brief description (redacted)
- Redaction: secrets, tokens, and credentials must be replaced with a stable placeholder (e.g. `[REDACTED]`) before the entry is written.
- Example request:
  ```
  2026-12-28T23:17:00-0600 (<agent_id>:<admin_id>) request: approve addition of interactions-logging section to AGENTS.md
  ```
- Example action:
  ```
  2026-12-28T23:18:12-0600 (<agent_id>:<admin_id>) action: opened PR #5 adding Agent interactions logging section
  ```
- Append-only; do not rewrite earlier entries. Bulk rewrite is a procedural exception that must be noted.
