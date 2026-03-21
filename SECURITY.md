# Security Policy

## Supported Versions

| Version | Supported          |
|---------|--------------------|
| 1.x     | ✅ Active support   |
| < 1.0   | ❌ No support       |

## Reporting a Vulnerability

The AXAR team takes security seriously. If you discover a security vulnerability,
please report it responsibly.

### How to Report

1. **DO NOT** open a public GitHub issue for security vulnerabilities.
2. Email your findings to **security@akshar.dev**.
3. Include the following in your report:
   - Description of the vulnerability
   - Steps to reproduce
   - Potential impact assessment
   - Suggested fix (if any)

### Response Timeline

| Action | Timeline |
|--------|----------|
| Acknowledgment | Within 48 hours |
| Initial assessment | Within 5 business days |
| Fix development | Within 30 days (critical) |
| Public disclosure | After fix is released |

### What to Expect

- You will receive an acknowledgment within 48 hours.
- We will work with you to understand and validate the issue.
- We will develop and test a fix before public disclosure.
- You will be credited in the security advisory (unless you prefer anonymity).

## Security Measures

AXAR implements the following security measures:

### Data Protection
- SHA-256 file integrity verification
- Encrypted secret storage with rotation scheduling
- API key management with hash-based storage
- No plain-text credential storage

### Access Control
- Role-based access control (RBAC)
- Principle of least privilege
- API key scoping and rate limiting
- Session-based authentication

### Audit & Compliance
- Comprehensive audit logging with severity levels
- SOC2/ISO27001/GDPR/HIPAA compliance framework
- Automated threat detection rules
- Security policy enforcement

### Development Practices
- Dependencies audited with `cargo audit`, `go vuln`, `pip audit`
- Static analysis with `clippy`, `go vet`, `ruff`
- No unsafe code without explicit justification and review
- Regular dependency updates

## Known Security Considerations

- AXAR operates with read-only filesystem access by default
- Database files are stored locally with user-level permissions
- Network communication (telemetry) uses localhost by default
- Plugin execution is sandboxed within the Lua runtime

## Acknowledgments

We thank the following individuals for responsibly disclosing vulnerabilities:

*No vulnerabilities reported yet.*
