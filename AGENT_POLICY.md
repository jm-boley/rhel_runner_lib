# Agent Policy

All notable changes to the audit, review, and changelog policy for this library are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

This file is the single source of truth for policy that governs how `AGENTS.md`, `REVIEWS.md`, and `CHANGELOG.md` are maintained. Changes to those documents that affect audit or changelog rules must be reflected here.

## Current agent policy schema

The normative checklist in `AGENTS.md` (items 1–12) is the current policy. The following mapping shows the primary compliance regimes and control IDs that each item supports. The mapping is lightweight and non-exhaustive; it exists to make gaps and proposed additions easier to justify.

**Regimes cited**
- NIST SP 800-53 Rev 5 (AU, AC, CM, SI, SR families)
- DISA STIG for RHEL (SRG-OS-* audit and privilege rules)
- FedRAMP baselines (as they select the above NIST controls)
- High-assurance practices (DARPA HACMS spirit: explicit contracts, residual-risk documentation)

### Policy matrix

| AGENTS.md item | Primary controls / SRGs supported | Notes |
|----------------|-----------------------------------|-------|
| 1. Exit-code contract | AU-2, AU-3, AU-12; CM-6 | Stable, documented failure modes improve audit-record content and generation. |
| 2. Termination policy | AU-5; SI-11 | Controlled response to logging and error conditions; only designated paths terminate. |
| 3. Privilege | AC-6; SRG-OS-000* least-privilege rules | Explicit rejection of root / sudo. |
| 4. Preamble integrity | AU-2, CM-6, SI-7 | Load-time verification of environment, privilege, and dependencies before any work. |
| 5. Path safety | AC-6, SI-10, CM-6 | Canonicalization and rejection of forbidden locations. |
| 6. Coreutils portability | CM-6, SI-7 | Explicit residual risk for non-GNU environments. |
| 7. Shell-option contract | CM-6, SI-11 | Enforced `set -u` / `pipefail` reduces undefined behavior. |
| 8. Logging integrity | AU-3, AU-5, AU-9 | Fallback chain, re-entrancy guard, sanitization of untrusted data. |
| 9. Resource bounds | SI-7, AU-4 | Constant-time load path; safe temporary fd handling. |
| 10. Bootstrap | CM-6, AU-12 | Runner-controlled discovery; only documented exit codes. |
| 11. Auditability | AU-2, AU-3, AU-12 | Every failure path produces a diagnostic. |
| 12. Bash 4.4 / nounset-safe access | SI-7, CM-6 | Prevents runtime aborts that would lose audit records. |
| Assessment / remediation separation | SP 800-53A (assessment methods); CM-3; AU-6 | Assessment (examine) must complete and be approved before any remediation is applied to live sources. |
| Review parameters and reporting | AU-6 | Audits at each commit, scoped to updated code; findings reported via review-item IDs in auditing/REVIEWS.md, closed via auditing/REMEDIATIONS.md, and summarized in dated human-readable reports under reports/. Open items carry forward. Formatting of all artifacts is defined in FORMATTING.md (mandatory read before emission). “Unusual” activity is defined as process-bypass or integrity events (unapproved live-source changes, history rewrites, missing reports, etc.). |
| Disposition recording | AU-6; STIG checklist practice | Every review annotation ends with an explicit disposition: satisfied, defect (with mitigation), or residual risk. |
| Policy-document re-validation | CM-3; AU-6; FedRAMP documentation review | AGENTS.md and AGENT_POLICY.md re-validated at least annually or on any change; AGENT_POLICY.md updates require dual (agent + administrator) review against the regimens and control IDs touched. |

Auditor instructions and review-annotation format support AU-6 (review and analysis) and CM-3 (configuration change control) by making the criteria and the evidence trail versioned and append-only.

### Working revision deltas
- [add] Policy-as-code domain and automated generation pipeline recorded as high-priority under-review item.
- [add] Session-start attestation that AGENTS.md and FORMATTING.md have been read/re-read; proceeding without it is unusual activity.
- [add] Explicit clarification requirement for ambiguous administrator requests and mandatory planned-action restatement + confirmation before the update stage.
- [add] Clarified intent and role of .tmp/ backups; temporary, non-persistent locks that should never be admitted to the repository.
- [add] Agent interactions logging: normative requirement to log agent-administrator and agent-to-agent instructions (including those issued by the agent on watch) and the actions taken in response.
- [add] Interactions-log triggers defined as separate request-summary and action-taken events.
- [add] Identity pair (`<agent_id>:<admin_id/agent_id>`) taken from authenticated runtime/session context; spoofing is a defect.
- [add] Mandatory redaction of secrets, tokens, and credentials from all interactions-log entries.
- [add] Interactions-log update and rotation procedures identical to those for REVIEWS.md / REMEDIATIONS.md; format rules live in FORMATTING.md.
- [add] Provisional hybrid logging-path failure protocol (best-effort for request summaries; hard stop for repository-mutating actions unless waived). Under ongoing review and may be revised.
- [add] Unusual-activity definition expanded to include any agent-issued instruction (including from the agent on watch) or any action taken without a corresponding interactions-log entry.

## Changelog

### [0.1.0] - 2026-12-26

#### Added
- Initial policy document.
- Placeholder for the current agent policy schema (to be filled).
- Under-review candidates drawn from RHEL/DISA STIG SRGs, NIST SP 800-53 Rev 5 (AU family), FedRAMP baselines, and DARPA high-assurance practices.
- Source-file modification procedure: mandatory timestamped backup in `.tmp/` before any edit; backup acts as exclusive lock until administrator review.

### [0.1.1] - 2026-12-27

#### Added
- Two-phase audit and remediation procedure (assessment is read-only; update requires explicit administrator approval).
- Explicit mapping of the assessment/remediation separation to NIST SP 800-53A assessment methods, CM-3, and AU-6.
- Defined review parameters (commit-scoped audits) and mandatory human-readable report artifact under reviews/.
- Formal definition of “unusual” activity for AU-6 (process-bypass and integrity events).
- Explicit three-way disposition requirement (satisfied / defect with mitigation / residual risk) on every review annotation.
- Report Findings section differentiated for code audits versus policy audits.
- Annual (or on-change) re-validation cadence for policy documents; dual agent + administrator review required for AGENT_POLICY.md updates.

### [0.2.0] - 2026-12-28

#### Added
- Human review hand-off formalized: humans perform assessment-phase actions only and submit to the agent on watch.
- Review item IDs (R-YYYYMMDD-NNN) required on every REVIEWS.md annotation.
- REMEDIATIONS.md introduced as append-only companion for closed items.
- FORMATTING.md introduced as the normative reference for all annotation, remediation, and report emission formats. AGENTS.md retains only the procedural control loop and a mandatory pointer; agents must read FORMATTING.md before emitting any artifact.
- Dual-document scaffolding: procedure stays in AGENTS.md; formatting templates, dispositions, ID formats, and rotation rules move to FORMATTING.md for on-demand consultation.
- Code and policy reports filed as separate files when both appear in the same cycle.

#### Changed
- Human-readable reports deferred to daily/weekly cadence or on-request; must distinguish open/closed and cross-reference REVIEWS.md with REMEDIATIONS.md.
- “Missing report” unusual-activity rule applies only to agent-generated annotations.
- Report structure expanded to Passed audits / Open issues / Closed issues with explicit ID citation, before/after snapshots, and disposition-to-REMEDIATIONS.md linkage (AU-6 evidence completeness).
- Report cadence fixed at three-day (or on-request) rather than daily/weekly; open items carry forward across cycles.
- Review and remediation dispositions differentiated: residual risk is code-audit only on reviews; needs review is policy-audit only on remediations.

## Under review
The following candidate items are under consideration for addition to the normative checklist or auditor instructions. They are not yet binding.

### Policy-as-code domain and automated generation pipeline (HIGH PRIORITY)
- Introduce an isolated policy/ domain as the single source of truth for controls and regimen baselines.
- Machine-readable sources: controls.yaml (NIST/RHEL/STIG control matrix) and versions.yaml (regimen baselines, schema version, changelog).
- JSON Schema (or equivalent) under policy/schema/ to enforce structure.
- Jinja2 templates that deterministically render AGENTS.md and a human-readable compliance matrix.
- Single-entrypoint CLI (render_policy.py) supporting --build, --check, and --attest.
- GitHub Actions workflow that fails on drift between sources and generated artifacts.
- CODEOWNERS locking of policy/ and generated files to maintainers.
- Attestation artifact (control IDs + schema version + render commit) stored under auditing/ or attached to releases.
- Maps to CM-3, CM-6, AU-6, and FedRAMP documentation review; intended as the long-term replacement for hand-maintained policy documents.

### Audit-record content and integrity (NIST AU-3, AU-9; STIG SRG-OS-000* audit rules)
- Require every log line to contain: timestamp (already present), process/agent identity, severity, and a stable event type or function identifier.
- Explicitly forbid logging of secrets, tokens, or full command lines that may contain credentials (AU-3(1) additional information must be justified; default is minimize).
- Consider a rule that log output must remain parseable under `LC_ALL=C` even when fallback paths (`echo`) are taken.

### Failure of the logging path (NIST AU-5)
- Document the exact behavior when the primary log fd, stderr, and `echo` all fail (currently returns `EX_IOERR`). Decide whether this should be treated as a hard stop for runners that declare audit criticality.
- Add a checklist item that any function which can suppress logging (e.g., by clearing `DIE_ON_IOERR`) must be called out as residual risk.

### Time-stamp precision and correlation (NIST AU-8; STIG)
- Current timestamp is second-granularity ISO-like. Confirm whether sub-second or explicit UTC (`Z`) is required for the intended consumers; if not, document the choice.
- Note that the library does not itself guarantee clock synchronization (host responsibility).

### Privileged-command and execution auditing (STIG SRG-OS-000471/472)
- For any future helper that invokes external commands with elevated rights or that constructs command lines from external data, require an explicit audit log of the invocation (command name + sanitized arguments) before execution.
- Current `require` only checks presence; a future “execute with audit” helper would need this rule.

### Protection of the audit trail itself (NIST AU-9; STIG)
- `REVIEWS.md` and `CHANGELOG.md` are the library’s audit trail. Add a rule that agents must not rewrite history (already present) and that any bulk edit must be noted as a procedural exception.
- Consider whether the library should refuse to run if it detects it is being sourced from a world-writable location (lightweight integrity check).

### Least privilege and non-root (already strong; STIG/NIST AC-6)
- Current privilege gate is solid. Optional tightening: explicitly reject `capsh` or file-capability elevation if those become relevant later.

### Formal-methods / high-assurance influence (DARPA HACMS, seL4)
- Not directly applicable to Bash, but the spirit maps to:
  - Prefer small, single-purpose functions with explicit contracts (already the style).
  - Require that every public function’s docbox list its failure modes and the exact `SYSEXITS` codes (tighten existing item 1).
  - Add a rule that new safety nets (e.g., for `NONGLIBC_COREUTILS`) must be accompanied by a maintainer note explaining the residual risk they do *not* cover.

### Supply-chain / dependency hygiene (NIST SR family spirit)
- `require` is presence-only. Add an explicit checklist item that version or feature probing is out of scope unless a caller-supplied probe is provided (already decided; make it normative).

### Review-protocol hygiene
- Require that every defect closed in a session produce both a `REVIEWS.md` annotation *and* a corresponding `CHANGELOG.md` bullet before the session ends (we already do this; make it an auditor instruction).
- Add a rule that an agent must re-read the on-disk file immediately before declaring a defect closed (guards against the editor-sync issue observed tonight).
