# Changelog

All notable changes to **RxDBDotNet** are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [2.0.0] - 2026-12-12

### Breaking Changes

- **Custom subscription resolver extensibility (`IResolverContext`):** `SubscriptionResolver<TDocument>` is now non-sealed and `DocumentChangedStream` is `virtual` with a new `IResolverContext context` parameter (`DocumentChangedStream(ITopicEventReceiver, List<string>?, IResolverContext, CancellationToken)`). Added `AddReplicatedDocument<TDocument, TSubscriptionResolver>()` for per-connection tenant isolation, claims checks, and custom filtering/projection.
- **7-digit `ReplicationCheckpointDateTime` GraphQL scalar:** `Checkpoint.UpdatedAt` and `{Document}InputCheckpoint.UpdatedAt` now use `CheckpointDateTimeType` (`ReplicationCheckpointDateTime`), serializing seven fractional-second digits (`yyyy-MM-ddTHH:mm:ss.fffffffZ` / `zzz`) while accepting legacy three-digit millisecond inputs. Document `UpdatedAt` fields remain on Hot Chocolate's `DateTime` scalar.
- **Upfront `Operation.Read` enforcement on push mutations:** When any `Operation.Read` policy is configured for a document type, `MutationResolver<TDocument>.PushDocumentsAsync` enforces all `Operation.Read` policies before reading stored documents or returning early on empty batches, preventing unauthorized conflict-response disclosure.
- **Upfront all-operation batch write authorization:** For conflict-free push batches, `MutationResolver<TDocument>` authorizes every required write operation (`Operation.Create`, `Operation.Update`, and `Operation.Delete` for soft deletes) before invoking any mutating `IDocumentService<TDocument>` method, preventing partial writes on mixed batches.
- **All-policy evaluation for stacked policies:** `AuthorizationHelper.AuthorizeAsync` now evaluates every `PolicyRequirement` matching `(DocumentType, Operation)` and denies access if any policy fails.
- **Non-null push payload document arrays on mapped errors:** `PushPayloadNonNullDataTypeInterceptor` ensures replication push payloads return `[]` instead of `null` for the document list field when mapped errors (`AuthenticationError`, `UnauthorizedAccessError`, or custom `DocumentOptions<TDocument>.Errors`) occur.
- **Aspire removed from `example/`:** Replaced `example/LiveDocs.AppHost` and `example/LiveDocs.ServiceDefaults` with `example/docker-compose.yml` (SQL Server 2022 and Redis 7) and direct `dotnet run --project example/LiveDocs.GraphQLApi`.

### Added

- **First-class SQL Server provider (`RxDBDotNet.SqlServer`):** Added companion NuGet package `RxDBDotNet.SqlServer` (`ISqlServerReplicatedEntity`, `SqlServerDocumentService<TDbContext, TEntity, TDocument>`, native EF Core `MIN_ACTIVE_ROWVERSION()` and `SYSDATETIMEOFFSET()` `DbFunction` translations, fail-closed startup `rowversion` model validation, and RCSI helpers), plus core database-agnostic push execution hooks (`IDocumentService<TDocument>.ExecutePushAsync` default interface method, `DocumentConcurrencyException`, and `MutationResolver<TDocument>` post-rollback conflict recovery) so core `RxDBDotNet` stays open for additional community database providers while `v2.0.0` natively supports and is tested against SQL Server.
- **Formal verification (TLA+ / TLC):** Added executable replication protocol specification in `formal/replication-protocol/RxDBReplicationProtocol.tla`, verified safe configuration `Protocol.cfg` (six safety invariants and two liveness properties with deadlock checking enabled), five `Finding*.cfg` contract-boundary counterexamples, and deterministic runner `./scripts/check_tla.sh` with unit tests.
- **Property-based & expanded integration tests:** Added deterministic seeded `CsCheck` property tests (`ReplicationPropertyTests.cs`) plus real SQL Server and Redis integration tests covering tie-tolerant pagination, concurrent push races, deterministic TOCTOU barrier races, concurrent duplicate-create races, RCSI `MIN_ACTIVE_ROWVERSION()` commit-order visibility, fail-closed missing-`RowVersion` validation, custom subscription resolvers, per-document topic filtering, push authorization, and tombstones/idempotency.
- **Supply-chain & CI hardening:** Added `packages.lock.json` lockfiles (`RestorePackagesWithLockFile=true`), lockfile bijection guard (`scripts/check-nuget-lockfiles.py`), tracked-secret scanner (`scripts/check-tracked-secrets.py`), fail-closed `100.00%` public-API-only line and branch coverage gate across both `RxDBDotNet` and `RxDBDotNet.SqlServer` (`scripts/check_coverage.py` + Codecov `100%` target, zero `InternalsVisibleTo` or `[ExcludeFromCodeCoverage]` in `src/` or root MSBuild `*.props`/`*.targets`), unified `.github/workflows/ci.yml`, `.github/dependabot.yml`, and hardened `.github/workflows/release.yml` with SLSA build provenance attestation and NuGet OIDC Trusted Publishing for both `RxDBDotNet` and `RxDBDotNet.SqlServer`.
- **Documentation & OSS governance overhaul:** Overhauled `README.md`, added six guides under `docs/` (`getting-started.md`, `authentication-and-subscriptions.md`, `security-model.md`, `checkpoint-precision.md`, `formal-verification.md`, `migration-v1-to-v2.md`), added `AGENTS.md`, `.agents/skills/*`, `GOVERNANCE.md`, `CHANGELOG.md`, YAML Issue Forms, `.github/pull_request_template.md`, and deterministic yearless license/package copyright metadata.

### Changed

- Migrated `example/LiveDocs.GraphQLApi` entities and document services onto `RxDBDotNet.SqlServer` with `[Timestamp] byte[] RowVersion` concurrency tokens, `READ_COMMITTED_SNAPSHOT ON` initialization, and full 7-digit `UpdatedAt` preservation for checkpoints.
- Updated .NET (`HotChocolate` `13.9.21`, `Microsoft.AspNetCore.Authentication.JwtBearer` `8.0.34`, `Microsoft.EntityFrameworkCore` `8.0.34`, `StackExchange.Redis` `3.5.0`, analyzers, test packages) and `example/livedocs-client` dependencies (Next.js `15.x`, RxDB `17.x`, Node `22.x`).
- Refreshed `CONTRIBUTING.md`, `SECURITY.md`, and `CODE_OF_CONDUCT.md` (Contributor Covenant v2.1).
- Trimmed legacy ReSharper rules from `.editorconfig` while preserving all standard EditorConfig and Roslyn analyzer rules.

### Removed

- Removed legacy editor/assistant configuration files, `RxDBDotNet.sln.DotSettings`, orphaned example design/roadmap notes, and legacy Markdown issue templates.

## [1.2.1] - 2024-10-27

### Added

- Support for configuring multiple named authentication schemes for GraphQL subscriptions via `ReplicationOptions.Security.TryAddSubscriptionAuthenticationScheme(...)`.

### Changed

- Updated `README.md` with multi-scheme subscription authentication documentation.

## [1.1.5] - 2024-09-16

### Security

- Overwrote client-provided `UpdatedAt` timestamps with server-side UTC timestamps in `MutationResolver<TDocument>` per RxDB replication security guidelines.

### Changed

- Updated example client and macOS development documentation.

## [1.1.3] - 2024-09-15

### Changed

- Enhanced diagnostic logging in the WebSocket JWT authentication interceptor to aid troubleshooting rejected subscription connections.

## [1.1.2] - 2024-09-14

### Added

- Support for OpenID Connect (OIDC) configured JWT authentication with dynamic signing-key retrieval and rotation in GraphQL subscriptions.
- Initial `SECURITY.md` vulnerability disclosure policy.

### Changed

- Updated CI/release workflows and contributor documentation.

## [1.0.4] - 2024-09-13

### Fixed

- Aligned WebSocket subscription `ConnectionInit` payload parsing with RxDB's expected message format.

## [1.0.3] - 2024-09-13

### Fixed

- Fixed authorization handling on replication subscription fields.

## [1.0.2] - 2024-09-12

### Changed

- Published source/symbol metadata alongside the NuGet package.

## [1.0.1] - 2024-09-07

### Fixed

- Stopped overriding caller-configured `AddMutationConventions()` settings when registering replication services.

## [1.0.0] - 2024-09-05

### Added

- Initial stable release of `RxDBDotNet` implementing pull queries, push mutations with conflict detection, subscription streams, Hot Chocolate filtering, and ASP.NET Core authorization policies.

[Unreleased]: https://github.com/Ziptility/RxDBDotNet/compare/v2.0.0...HEAD
[2.0.0]: https://github.com/Ziptility/RxDBDotNet/compare/v1.2.1...v2.0.0
[1.2.1]: https://github.com/Ziptility/RxDBDotNet/compare/v1.1.5...v1.2.1
[1.1.5]: https://github.com/Ziptility/RxDBDotNet/compare/v1.1.3...v1.1.5
[1.1.3]: https://github.com/Ziptility/RxDBDotNet/compare/v1.1.2...v1.1.3
[1.1.2]: https://github.com/Ziptility/RxDBDotNet/compare/v1.0.4...v1.1.2
[1.0.4]: https://github.com/Ziptility/RxDBDotNet/compare/v1.0.3...v1.0.4
[1.0.3]: https://github.com/Ziptility/RxDBDotNet/compare/v1.0.2...v1.0.3
[1.0.2]: https://github.com/Ziptility/RxDBDotNet/compare/v1.0.1...v1.0.2
[1.0.1]: https://github.com/Ziptility/RxDBDotNet/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/Ziptility/RxDBDotNet/releases/tag/v1.0.0
