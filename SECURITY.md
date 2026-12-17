# Security Policy

## Supported versions

| Version | Supported |
|---|---|
| v3.1.6 baseline | ✅ |
| Older releases | ❌ (please upgrade) |

## Reporting a vulnerability

Please report suspected vulnerabilities privately to
**<security-contact-email>** (placeholder — replace with the maintainer's
monitored security contact before publishing). Do not open a public issue
for security reports.

Include: affected component/version, reproduction steps, and impact.
We aim to acknowledge reports within a few business days and to ship a fix
or mitigation as soon as practical. Credible reporters are credited in the
release notes (with permission).

## Handling secrets

- Never commit plaintext credentials, decrypted `*.auto.tfvars`, private
  keys, or token files. vCenter/guest credentials belong in SOPS-Age
  encrypted files under `secure/` (see `.sops.yaml`).
- If you believe a secret was committed by accident, contact the maintainer
  privately first — rotating credentials matters more than rewriting
  history in public.
