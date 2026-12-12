# Security Policy

## Supported Versions

Security updates and patches are released for the current major release line:

| Version | Supported |
| :--- | :--- |
| `2.x` | Yes |
| `< 2.0` | No — upgrade to `2.x` ([Migration Guide](docs/migration-v1-to-v2.md)) |

[![NuGet version](https://img.shields.io/nuget/v/RxDBDotNet.svg?style=flat-square)](https://www.nuget.org/packages/RxDBDotNet/)

## Security Architecture & Boundaries

Before reporting a suspected vulnerability, please review [docs/security-model.md](docs/security-model.md), which documents:

- Guarantees enforced directly by `RxDBDotNet` (upfront `Operation.Read` on push mutations, upfront all-operation batch write authorization, stacked policy evaluation, non-null push conflict arrays, server-side `UpdatedAt` overwriting, and fail-closed WebSocket JWT/OIDC authentication) and `RxDBDotNet.SqlServer` (SQL Server `RowVersion` optimistic concurrency control and RCSI `MIN_ACTIVE_ROWVERSION()` pull visibility).
- Persistence contracts that custom `IDocumentService<TDocument>` implementations on other databases—and application-level tenant/row-level isolation across all databases—are responsible for enforcing.

## Reporting a Vulnerability

Please **do not** disclose suspected security vulnerabilities in public GitHub issues, pull requests, or discussions.

Report vulnerabilities privately using GitHub's **[Private Vulnerability Reporting](https://github.com/Ziptility/RxDBDotNet/security/advisories/new)** feature:

1. Navigate to the [RxDBDotNet repository](https://github.com/Ziptility/RxDBDotNet).
2. Open the **Security** tab.
3. Click **Report a vulnerability** and complete the advisory form.

Please include as much detail as possible to help us reproduce and assess impact:

- Affected `RxDBDotNet` / `RxDBDotNet.SqlServer`, `.NET`, and `HotChocolate` versions.
- Clear description of the vulnerability and security impact.
- Minimal reproduction steps, proof-of-concept query/mutation/subscription payloads, or logs.

### Response Targets

- **Acknowledgment**: Within **2 business days**.
- **Initial investigation & triage**: Within **7 business days**.
- **Remediation & coordinated disclosure**: Once confirmed, we will coordinate a fix, publish a patched release on NuGet.org, and publish a GitHub Security Advisory crediting the reporter (if desired).

## Preferred Language

Please submit vulnerability reports in **English**.
