# Security policy

## Supported version

Security fixes are applied to the latest version on the default branch.

## Reporting a vulnerability

Please use the repository's private **Security → Report a vulnerability** flow. Do not include credentials, private screenshots, personal files, or active secrets in a public issue.

Include:

- the affected feature and version;
- clear reproduction steps;
- the expected and actual behavior;
- the potential privacy or security impact;
- a minimal, redacted sample when one is necessary.

## Security model

GrorPo is local-first. OCR and Privacy Shield processing run on the Mac. The app does not include analytics or background telemetry. Network access occurs only when the user starts the internet speed test. Secure Work Mode uses the real macOS Lock Screen and never asks for or stores the user's password.

Custom scripts are powerful and may read or modify every file passed to them. Only add scripts you understand and trust.
