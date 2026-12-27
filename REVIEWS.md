# REVIEWS.md

Append-only compliance review log for the core library.

Format and agent instructions are defined in AGENTS.md. Do not rewrite earlier entries; only append.

## \[0.1.2\] - 2026-12-25

### \[0-core.sh\]

- (22:03:00.000-0600, grok-4.7) header: normative SysGov checklist and auditor instructions added; document-control block placed after compliance section for agent priority.
- (22:03:00.000-0600, grok-4.7) global: privilege gate strengthened with EUID/id -u cross-check and SUDO\_\* rejection; EX_NOPERM on any uid-0 indication.
- (22:03:00.000-0600, grok-4.7) validate_path: LC_ALL=C diagnostic mapping documented; NONGLIBC_COREUTILS safety nets (ancestor walk, dangling-symlink rejection) confirmed gated and sufficient for BusyBox/musl.
- (22:03:00.000-0600, grok-4.7) zerodisk_mkfd / zerodisk_consume: fd ≥ 3 contract enforced; unlinked temp-fd pattern and --require-newline / --fail-no-newline modes reviewed; no musl-specific divergence.
- (22:03:00.000-0600, grok-4.7) log / log_multiline / die: fallback chain, re-entrancy guard, and “log never exits” contract confirmed; DIE_ON\_\* honored on all paths.
- (22:03:00.000-0600, grok-4.7) global: set -u / pipefail requirement and nameref relax-and-restore pattern stated as load-time contract.
- (22:03:00.000-0600, grok-4.7) header: MIT license and 0.1.2-alpha versioning adopted; changelog initialized with the above conclusions.
- (22:03:00.000-0600, grok-4.7) global: no defects against the normative checklist; residual risks (C-locale string matching, BusyBox best-effort) explicitly documented.
- (22:18:00.000-0600, grok-4.7) zerodisk_close: fd check updated to ≥ 3 to match zerodisk_mkfd/zerodisk_consume contract; illegal fd returns EX_USAGE without calling die (no recovery path for corrupted descriptor); docbox added. No defects remaining.

## \[0.1.2\] - 2026-12-26

### \[0-core.sh\]

- (21:12:00.000-0600, grok-4.7) require: additional load-time call added for POSIX/bash built-ins (command, type, printf, read, mapfile, local) plus direct \[\[ test; satisfies preamble-integrity item 4; no defects.
- (22:20:00.000-0600, grok-4.7) require: docbox updated to pure-presence contract; --allow-empty opt-in for zero-argument no-op; dependency-name screening (^\[a-zA-Z\]\[a-zA-Z0-9.\_-\]+$) rejects untrusted input as EX_DATAERR; Bash 4.4 empty-array expansion trap closed by zero-arg guard; typo strict=0 corrected. Checklist items 1, 4, 8, 12 satisfied. No defects remaining.
- (22:54:00.000-0600, grok-4.7) _log__send: re-entrancy guard, fallback chain (fd → stderr → echo), and nounset-safe access confirmed. Returns only documented SYSEXITS codes; never exits. Checklist items 1, 2, 8, 12 satisfied. No defects.
- (22:57:00.000-0600, grok-4.7) log: $# guards before positional access; rank lookup uses :- default (Bash 4.4-safe); never exits on FATAL; DIE_ON_* honored. Checklist items 1, 2, 8, 12 satisfied. No defects.
- (22:58:00.000-0600, grok-4.7) log_multiline: empty-array expansion of batch[@] under Bash 4.4 + nounset was unguarded; added ${#batch[@]} test before the loop. Checklist item 12 defect corrected. No remaining defects.
- (23:08:00.000-0600, grok-4.7) log_multiline: zero-argument guard added before "$@" expansion (user edit). Bash 4.4 + nounset hazard closed. AGENTS.md item 12 updated to forbid unguarded "$@" expansions. No defects remaining.
- (23:10:00.000-0600, grok-4.7) die: $# guards before all positional access; "$@" expansion only after explicit zero-arg test; never returns; does not call log FATAL. Checklist items 1, 2, 8, 12 satisfied. No defects.
- (23:15:00.000-0600, grok-4.7) zerodisk_mkfd: inverted fd-range test (valid ≥3 fds were rejected); corrected to ! [[ =~ ]]. Checklist items 1, 9 satisfied after fix. No defects remaining.
- (23:13:00.000-0600, grok-4.7) zerodisk_consume: multiple defects — fd range test used unbound fd; read targeted msg but later code used msg_data; --fail-no-lf was a no-op and newline logic ignored flags. Requires correction before next review. Checklist items 1, 12 violated.
- (23:44:00.000-0600, grok-4.7) zerodisk_consume: all prior defects closed (fd test uses _fd, read targets msg_data, --fail-no-lf sets enforce_nl, newline append is conditional). Checklist items 1, 8, 12 satisfied. No defects remaining.
- (23:47:00.000-0600, grok-4.7) zerodisk_close: added $# == 0 guard before $1 access (Bash 4.4 + nounset). Checklist item 12 defect corrected. No defects remaining.

## \[0.1.2\] - 2026-12-27

### \[global\]

- (15:04:00.000-0600, jm-boley) PRED_RCS[EXT_FAILURE]: changed from 2 to 3 to disambiguate from Bash external exit code 2 (user/other error). Exit-code contract (item 1) residual risk closed. Satisfied.
