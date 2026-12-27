# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.2] - 2026-12-26

### Added
- Initial public alpha of the core library.
- Logging, die, require, validate_path, zerodisk_* helpers.
- NONGLIBC_COREUTILS probe and musl/BusyBox safety-net gates.
- Privilege gate (EUID / id -u rejection; no root escape hatch).
- Normative SysGov compliance checklist (see AGENTS.md).
- Load-time verification of required POSIX/bash built-ins (command, type, printf, read, mapfile, local, [[).

### Changed
- require() now performs strict screening of dependency names (rejects illegal characters) and treats zero arguments as a usage error by default. Callers that need a safe no-op for externally supplied lists may pass --allow-empty. Pure presence test; no version or feature probing.

### Fixed
- log_multiline: guarded empty-array expansion to remain Bash 4.4 + nounset safe.
- log_multiline: added zero-argument guard before "$@" expansion (Bash 4.4 + nounset).
- zerodisk_mkfd: corrected inverted fd-range test (valid descriptors ≥ 3 were rejected).
- zerodisk_consume: corrected fd range test, read target, --fail-no-lf flag handling, and conditional newline logic.
- zerodisk_close: added zero-argument guard before $1 access (Bash 4.4 + nounset).
