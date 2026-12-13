# Security Policy

## Plain-English Overview

`RxDBDotNet` and `RxDBDotNet.SqlServer` implement the server-side RxDB GraphQL replication protocol for .NET 8 and Hot Chocolate `13.x`, including push/pull/subscription resolvers, WebSocket JWT/OIDC authentication, and SQL Server optimistic concurrency control (OCC) and RCSI pull visibility. A reportable security vulnerability is any flaw in `RxDBDotNet`, `RxDBDotNet.SqlServer`, or this repository's CI/release automation that bypasses authentication, authorization, topic isolation, concurrency/visibility safety invariants, or package supply-chain integrity.

## Supported Versions

Security fixes land on `main` and ship as signed Semantic Versioning releases on [GitHub Releases](https://github.com/Ziptility/RxDBDotNet/releases) and NuGet.org. Older major release lines do not receive backports:

| Version | Supported |
| :--- | :--- |
| `2.x` / `main` | Yes |
| `< 2.0` | No — upgrade via [docs/migration-v1-to-v2.md](docs/migration-v1-to-v2.md) |

## Reporting a Vulnerability

Please report security vulnerabilities **privately** using [GitHub's private vulnerability reporting for Ziptility/RxDBDotNet](https://github.com/Ziptility/RxDBDotNet/security/advisories/new).

- **Do not** disclose suspected vulnerabilities, bypasses, or exploit payloads in public GitHub issues, pull requests, commit messages, or comments.
- Submit reports in **English** where possible.
- Include the affected `RxDBDotNet` / `RxDBDotNet.SqlServer` version or commit SHA, `.NET` and `HotChocolate` versions, affected security boundary, observed versus expected behavior, and minimal reproduction steps or GraphQL/WebSocket payloads.

## In-Scope Vulnerability Classes

- **Authentication, authorization, and subscription isolation bypasses:** Any bypass of `Operation.Read` upfront push gating, upfront all-operation write batch authorization, stacked `PolicyRequirement` evaluation, `SubscriptionJwtAuthInterceptor` WebSocket JWT/OIDC verification, or `SubscriptionResolver<TDocument>` per-document topic filtering.
- **Replication protocol, checkpoint, and SQL Server safety flaws:** Any defect in `QueryResolver<TDocument>`, `MutationResolver<TDocument>`, `CheckpointDateTimeType`, `PushPayloadNonNullDataTypeInterceptor`, or `RxDBDotNet.SqlServer` (`SqlServerDocumentService`, `MIN_ACTIVE_ROWVERSION()` pull visibility, `SYSDATETIMEOFFSET()` stamping, `RowVersion` OCC, or startup fail-closed validation) that causes unauthorized document disclosure, partial unauthorized batch writes, silent lost updates, skipped committed documents under RCSI, or client-controlled timestamp spoofing.
- **CI, triage, lockfile, and release supply-chain integrity flaws:** Any defect in `scripts/check-nuget-lockfiles.py`, `scripts/check-tracked-secrets.py`, `scripts/check_coverage.py`, `scripts/check_tla.sh`, or `.github/workflows/` (`ci.yml`, `pr-review-signal.yml`, `release.yml`, `triage-and-review-gate.yml`) that weakens dependency locking, secret scanning, test/coverage verification, external-PR approval gating, or NuGet release provenance.

## Out-of-Scope / Trusted Computing Base Assumptions

Before reporting a suspected issue, review [docs/security-model.md](docs/security-model.md). The following lie outside this security policy unless triggered by a defect in `RxDBDotNet` or `RxDBDotNet.SqlServer`:

- **Custom non-SQL-Server `IDocumentService<TDocument>` providers and application-level tenant policies:** Host applications are responsible for implementing equivalent OCC/visibility semantics in custom non-SQL-Server providers and enforcing application-specific tenant/row-level authorization predicates (for example via `GetBaseEntityQuery()` and custom `SubscriptionResolver<TDocument>` subclasses).
- **Upstream platform and runtime boundaries:** Vulnerabilities strictly within the .NET runtime/SDK, ASP.NET Core, Hot Chocolate, Entity Framework Core, SQL Server, Redis, or the host operating system.
- **Local development fixtures:** Local-only development settings or sample credentials in `example/docker-compose.yml` and `example/LiveDocs.GraphQLApi` intended solely for localhost testing (not production deployment).

## Response, Coordinated Disclosure & Safe Harbor

- **Non-binding response and disclosure targets:** RxDBDotNet is maintained on a best-effort basis with no contractual SLA. As non-binding targets, maintainers aim to acknowledge private vulnerability reports within 7 days and coordinate public disclosure once a fix is released (or after 90 days from report receipt).
- **Confidentiality until release:** Keep private report details, unpatched reproductions, and advisory drafts strictly separate from public issues, pull requests, and documentation until a patched release is published.
- **Good-faith research (Safe Harbor):** Good-faith security research conducted against your own isolated local environment—without targeting third-party systems, accounts, or data—and reported privately under this policy is welcome.

## AI-Generated Reports & Quality Bar

Every vulnerability report must include a minimal, reproducible proof of concept demonstrating a concrete violation of an in-scope boundary above. Unverified automated scanner dumps, speculative AI-generated advisories, and reports targeting documented out-of-scope Trusted Computing Base boundaries will be closed without engagement.

## Release Verification

Official releases are built by [`.github/workflows/release.yml`](.github/workflows/release.yml) from signed annotated SemVer Git tags (`vX.Y.Z`) and publish deterministic `.nupkg`/`.snupkg` artifacts for both `RxDBDotNet` and `RxDBDotNet.SqlServer`, `SHA256SUMS.txt`, and GitHub SLSA build provenance attestations. To verify a release locally:

```sh
# Verify the signed annotated Git tag in a clone
git tag -v vX.Y.Z

# Verify downloaded package checksums (Linux: sha256sum; macOS: shasum -a 256)
sha256sum -c SHA256SUMS.txt
# macOS alternative:
shasum -a 256 -c SHA256SUMS.txt

# Verify GitHub SLSA build provenance attestations for both NuGet packages
gh attestation verify RxDBDotNet.X.Y.Z.nupkg --repo Ziptility/RxDBDotNet
gh attestation verify RxDBDotNet.SqlServer.X.Y.Z.nupkg --repo Ziptility/RxDBDotNet
```
