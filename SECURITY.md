# Security Policy

## Supported versions

| Version | Supported |
|---------|-----------|
| 0.1.x   | Yes       |

## Reporting a vulnerability

This is a homelab / portfolio library. There is no bug-bounty program.

If you believe you have found a security issue:

1. Open a private GitHub security advisory (preferred), or
2. Email the author at the address listed in the README.

Please include a description, steps to reproduce, and any relevant logs (with secrets redacted).

## Security posture

The library is developed under the rules in `AGENT_POLICY.md` and the normative checklist in `AGENTS.md`. Those documents map the controls to NIST SP 800-53, DISA STIG, and related regimes and are the authoritative statement of the project’s security and audit requirements.

Residual risks (including BusyBox/musl best-effort support and examine-only assessment in some environments) are documented in those files.
