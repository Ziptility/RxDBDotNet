# AGENTS.md

Repository guide for contributors and coding agents working in `Ziptility/RxDBDotNet` (public MIT-licensed .NET 8 NuGet library implementing the RxDB GraphQL replication protocol with Hot Chocolate `13.x`).

See [INTENT.md](INTENT.md) for the durable Owner Contract, core architectural invariants, and Radical Simplicity principles governing this repository across major versions.

## Repository Layout

- `src/RxDBDotNet/`: Core database-agnostic NuGet library (`RxDBDotNet`, targeting `net8.0` and Hot Chocolate `13.x`).
  - `Configuration/`: `ReplicationOptions`, `SecurityOptions`, `DocumentOptions<TDocument>`, `DocumentSecurityOptions<TDocument>`, `PolicyRequirement`.
  - `Diagnostics/`: `ReplicationDiagnostics` (opt-in `DiagnosticListener` `"RxDBDotNet.Replication"`), immutable transition event payloads (`ReplicationPullCompletedEvent`, `ReplicationPushAuthorizationFailedEvent`, `ReplicationPushCategorizedEvent`, `ReplicationPushAppliedEvent`, `ReplicationPushCommittedEvent`, `ReplicationPushConcurrencyConflictEvent`, `ReplicationSubscriptionDeliveredEvent`).
  - `Documents/`: `IReplicatedDocument`.
  - `Extensions/`: `GraphQLBuilderExtensions` (`AddReplication`, `AddReplicatedDocument<TDocument>`, `AddReplicatedDocument<TDocument, TSubscriptionResolver>`), `DocumentExtensions`, `PushPayloadNonNullDataTypeInterceptor`, root `Query`/`Mutation`/`Subscription` stubs.
  - `Models/`: `Checkpoint`, `DocumentPullBulk<TDocument>`, `DocumentPushRow<TDocument>`.
  - `Resolvers/`: `QueryResolver<TDocument>`, `MutationResolver<TDocument>`, `SubscriptionResolver<TDocument>`.
  - `Security/`: `AuthorizationHelper`, `DocumentOperation`, `Operation`, `Headers`, `SocketConnectPayload`, `SubscriptionJwtAuthInterceptor`.
  - `Services/`: `IDocumentService<TDocument>` (including default interface method `ExecutePushAsync`), `DocumentConcurrencyException`, `IEventPublisher`, `DefaultEventPublisher`.
  - `Types/`: `CheckpointDateTimeType` (`ReplicationCheckpointDateTime` GraphQL scalar).
- `src/RxDBDotNet.SqlServer/`: First-class SQL Server companion NuGet library (`RxDBDotNet.SqlServer`, targeting `net8.0` and EF Core SQL Server `8.0.34`), providing `ISqlServerReplicatedEntity`, `SqlServerReplicationFunctions` (`MIN_ACTIVE_ROWVERSION()`, `SYSDATETIMEOFFSET()`, `FilterVisibleToPull`), `SqlServerReplicationModelBuilderExtensions` (configuration + fail-closed `ValidateSqlServerReplicationModel` / `ValidateSqlServerReplicatedEntity`), `SqlServerReplicationDatabaseExtensions` (`IsReadCommittedSnapshotEnabledAsync` / `EnableReadCommittedSnapshotAsync`), `SqlServerReplicationDiagnostics` (opt-in `DiagnosticListener` `"RxDBDotNet.SqlServer.Replication"`), and `SqlServerDocumentService<TDbContext, TEntity, TDocument>`.
- `tests/RxDBDotNet.Tests/`: xUnit unit tests, `CsCheck` property tests (`ReplicationPropertyTests.cs`), and end-to-end SQL Server + Redis integration tests (`[Collection("DockerSetup")]`).
- `tests/RxDBDotNet.Tests.Setup/`: `TestScenarioBuilder`, `TestContext`, and Testcontainers SQL Server (`rxdbdotnet_test_db` on `127.0.0.1:1445`) + Redis (`rxdbdotnet_test_redis` on `127.0.0.1:3333`) bootstrap.
- `tests/RxDBDotNet.TestModelGenerator/`: Pre-build GraphQL test client generator invoked by the `GenerateGraphQLTestModel` MSBuild target in `RxDBDotNet.Tests.csproj`.
- `example/`:
  - `example/docker-compose.yml`: Local SQL Server 2022 (`127.0.0.1:1146`) and Redis 7 (`localhost:6380`).
  - `example/LiveDocs.GraphQLApi/`: .NET 8 GraphQL reference backend (`http://localhost:5414/graphql`, `/health`).
  - `example/livedocs-client/`: Next.js + RxDB reference frontend (`http://localhost:3000`).
- `formal/replication-protocol/`: Shared TLA+ core (`RxDBReplicationCore.tla`), full protocol model (`RxDBReplicationProtocol.tla`), verified safe model (`Protocol.cfg`), five contract-boundary counterexamples (`Finding*.cfg`), TLC trace-validation wrapper (`TraceValidation.tla`, `TraceValidation.cfg`), and protocol documentation.
- `tools/rxdb-verify/`: Pure stdlib Lean `v4.37.1` verification CLI (`rxdb-verify tla-trace`) with formally specified and proved core (`RxDBVerifyCore`), audited thin IO shell (`RxDBVerifyCLI`), isolated `specification/` (`lean-intent`, `regula standard-logical`, `0` comments via `.no-comments.json` + `comment-ratchet.json`, and `hard-to-vary` `FORMAL_PROOF` TCB audit in `specification/tcb-audit.md`). Replays recorded NDJSON runtime traces against `TraceValidation.tla` via pinned `tla2tools-v1.7.4.jar`.
- `scripts/`:
  - `scripts/check-nuget-lockfiles.py` (+ `test_check_nuget_lockfiles.py`): Enforces a 1-to-1 bijection between tracked `.csproj` and canonical `packages.lock.json` files.
  - `scripts/check-tracked-secrets.py` (+ `test_check_tracked_secrets.py`): Fail-closed scanner preventing secret-shaped data in tracked files.
  - `scripts/check_coverage.py` (+ `test_check_coverage.py`): Fail-closed `100.00%` line and branch coverage gate across both `src/RxDBDotNet/` and `src/RxDBDotNet.SqlServer/`, rejecting any `InternalsVisibleTo` or `[ExcludeFromCodeCoverage]` in `src/`.
  - `scripts/check-python-hygiene.py` (+ `test_check_python_hygiene.py`): Fail-closed Python 3.10+ stdlib-only `py_compile` and AST hygiene gate across `scripts/**/*.py` (rejects vacuous assertions, swallowed `AssertionError`, unseeded `random.*` calls, and `importlib.util.module_from_spec` calls missing `sys.modules` registration before `exec_module`).
  - `scripts/test_workflows_security.py`: Cross-workflow static concurrency, minimal-permissions, SHA-pinning, `persist-credentials: false`, zero-`run:`-interpolation, and caller/callee non-deadlock guards across all `.github/workflows/*.yml` files.
  - `scripts/check_tla.sh` (+ `test_check_tla.py`): Deterministic TLC verification of `Protocol.cfg` and all five `Finding*.cfg` counterexamples.
- `docs/`: User-facing guides (`getting-started.md`, `authentication-and-subscriptions.md`, `security-model.md`, `checkpoint-precision.md`, `formal-verification.md`, `migration-v1-to-v2.md`).
- `.agents/skills/`: Portable workflow runbooks for verification, formal verification, and releases.

## Core Library & Security Contracts

Preserve these invariants across all changes:

1. **Document Model (`IReplicatedDocument`):**
   - Documents expose `Guid Id`, `DateTimeOffset UpdatedAt { get; set; }`, `bool IsDeleted`, and `List<string>? Topics`.
   - Deletions are always soft deletes (`IsDeleted = true`).
   - Server resolvers always overwrite `UpdatedAt` before persisting so untrusted client clocks cannot manipulate ordering or checkpoints.
2. **Pull Pagination (`QueryResolver<TDocument>`):**
   - Uses strict tie-tolerant `(UpdatedAt, Id.ToString())` ordering (`d.UpdatedAt > cp.UpdatedAt || (d.UpdatedAt == cp.UpdatedAt && d.Id != cp.LastDocumentId && d.Id.ToString().CompareTo(cpIdStr) > 0)`) combined with Hot Chocolate `.Filter(context)`.
   - Non-empty responses advance the checkpoint to the last returned document's `(UpdatedAt, Id)`. Empty responses echo the incoming checkpoint unchanged (or `null`/`null` on initial empty pull).
   - Resolvers (`QueryResolver<TDocument>`, `MutationResolver<TDocument>`, `SubscriptionResolver<TDocument>`) MUST NOT use constructor injection per Hot Chocolate v13 DI rules; resolve per-request services from `IResolverContext` or method arguments.
3. **7-Digit Checkpoint Precision (`CheckpointDateTimeType` / `ReplicationCheckpointDateTime`):**
   - Bound explicitly to `Checkpoint.UpdatedAt` (while document `UpdatedAt` fields remain on the standard `DateTime` scalar).
   - Emits exact 7-digit fractional-second ISO-8601 strings (`yyyy-MM-ddTHH:mm:ss.fffffffZ` or `zzz`), matching `.NET` `DateTimeOffset` 100ns ticks and SQL Server `datetimeoffset(7)`.
   - Accepts legacy 3-digit millisecond inputs for backward compatibility; clients must treat `response.checkpoint` as an opaque resume token and echo it verbatim.
4. **Push Security & Atomicity (`MutationResolver<TDocument>`, `AuthorizationHelper`, `PushPayloadNonNullDataTypeInterceptor`):**
   - **Read gate before push categorization:** `PushDocumentsAsync` enforces all configured `Operation.Read` policies before calling `CategorizeDocumentsAsync` / `GetDocumentByIdAsync` or returning early on empty batches, preventing unauthorized conflict-response disclosure.
   - **Single-conflict whole-batch abort:** If any row conflicts, zero mutating `IDocumentService<TDocument>` methods are invoked and all conflicting server states are returned.
   - **Upfront all-operation write authorization:** For conflict-free batches, `AuthorizeBatchWritesAsync` evaluates every required write operation (`Operation.Create`, `Operation.Update`, and `Operation.Delete` when `IsDeleted` is `true`) before invoking any mutating `IDocumentService<TDocument>` method, preventing partial writes on mixed batches.
   - **Stacked policy evaluation:** `AuthorizationHelper.AuthorizeAsync` evaluates *every* matching `PolicyRequirement` for the `(DocumentType, Operation)` pair and denies access if any fails (`AuthenticationException` when unauthenticated; `UnauthorizedAccessException` when unauthorized).
   - **Non-null push payload array:** `PushPayloadNonNullDataTypeInterceptor` marks replication push fields registered via `AddReplicatedDocument` and coerces `null` payload document arrays to `[]` when mapped errors (`AuthenticationException`, `UnauthorizedAccessException`, or custom `DocumentOptions<TDocument>.Errors`) occur, preserving RxDB protocol array expectations.
5. **Subscriptions & Authentication (`SubscriptionResolver<TDocument>`, `SubscriptionJwtAuthInterceptor`, `DefaultEventPublisher`):**
   - `SubscriptionResolver<TDocument>.DocumentChangedStream(ITopicEventReceiver, List<string>?, IResolverContext, CancellationToken)` is `virtual` so applications can register subclasses via `AddReplicatedDocument<TDocument, TSubscriptionResolver>()` for tenant isolation, claims checks, and per-connection filtering/projection.
   - `SubscriptionResolver<TDocument>` enforces per-document topic filtering (`StringComparer.Ordinal`) on non-empty `DocumentPullBulk<TDocument>` payloads, yielding a new bulk containing only matching documents without mutating shared broadcast batches, while preserving empty-batch checkpoint forwarding and null/empty `topics` passthrough; `DefaultEventPublisher` publishes single-document `DocumentPullBulk<TDocument>` events on `Stream_{typeof(TDocument).Name}`.
   - `SubscriptionJwtAuthInterceptor` authenticates `graphql-transport-ws` `ConnectionInit` JWT Bearer tokens across `ReplicationOptions.Security.SubscriptionAuthenticationSchemes` in registration order (including dynamic OIDC metadata/key rotation) and rejects invalid connections with `4403: Forbidden`.
6. **SQL Server Provider & Host `IDocumentService<TDocument>` Persistence Contracts:**
   - **Native SQL Server support (`RxDBDotNet.SqlServer`):** `v2.0.0` natively supports and is tested against SQL Server via `RxDBDotNet.SqlServer`, while core `RxDBDotNet` stays database-agnostic so contributors can add providers for other databases. `MutationResolver<TDocument>` invokes `CategorizeDocumentsAsync` + `ApplyChangesAsync` inside `IDocumentService<TDocument>.ExecutePushAsync(...)` (after `Operation.Read` succeeds) and catches `DocumentConcurrencyException` outside `ExecutePushAsync` to re-read committed server state as standard RxDB conflict rows (never returning `[]` after a rolled-back concurrency exception).
   - **Concurrency protection (`FindingTOCTOU.cfg`):** `SqlServerDocumentService` fails closed on construction/model validation if `RowVersion` is not configured as a SQL Server `rowversion` concurrency token, captures `RowVersion` in `GetDocumentByIdAsync`, applies it as `OriginalValue` before saving updates/soft-deletes inside a retrying `ReadCommitted` transaction, and translates `DbUpdateConcurrencyException` and SQL `2627`/`2601` duplicate-create races into `DocumentConcurrencyException`. Custom non-SQL-Server providers must enforce equivalent OCC or serialized/row-locked transactions.
   - **Commit-order visibility & timestamps (`FindingCommitOrder.cfg`):** `SqlServerDocumentService` filters pulls natively via `[RowVersion] < MIN_ACTIVE_ROWVERSION()` (`FilterVisibleToPull`) under SQL Server RCSI (`READ_COMMITTED_SNAPSHOT ON`) and stamps `UpdatedAt` via DB-side `SYSDATETIMEOFFSET()` inside the write transaction before publishing post-commit events. Custom MVCC providers on other databases must supply equivalent commit-order timestamps or visibility watermarks.
7. **v2.x Compatibility Invariants:**
   - Maintain `net8.0` and Hot Chocolate `13.x` compatibility throughout `v2.x`.
   - Keep both `AddReplicatedDocument<TDocument>` and `AddReplicatedDocument<TDocument, TSubscriptionResolver>` overloads, `AddReplication`, and caller-controlled `AddMutationConventions()`.

## Build, Test, and Verification Commands

Run all commands from the repository root. Ensure `.NET 8.0 SDK` (`global.json`), `python3`, `node` (`22.x`), `java` (`17+` for TLC), and a Docker-compatible container runtime (for integration tests) are available on `PATH`.

### Guardrails & Static Checks

```bash
python3 -B -m unittest scripts/test_check_nuget_lockfiles.py
python3 -B scripts/check-nuget-lockfiles.py
python3 -B -m unittest scripts/test_check_tracked_secrets.py
python3 -B scripts/check-tracked-secrets.py
python3 -B -m unittest scripts/test_check_coverage.py
python3 -B -m unittest scripts/test_check_python_hygiene.py
python3 -B scripts/check-python-hygiene.py
python3 -B -m unittest scripts/test_workflows_security.py
python3 -B -m unittest scripts/test_triage_workflow.py
```

### Build & NuGet Pack

Compiler warnings and analyzer diagnostics are treated as errors (`TreatWarningsAsErrors=true`, `CodeAnalysisTreatWarningsAsErrors=true`, `AnalysisMode=All`, `EnforceCodeStyleInBuild=true`, `WarningLevel=9999`).

```bash
dotnet restore --locked-mode
dotnet build --configuration Release --no-restore
dotnet pack src/RxDBDotNet/RxDBDotNet.csproj --configuration Release --no-build --no-restore --output ./artifacts/nuget-check
dotnet pack src/RxDBDotNet.SqlServer/RxDBDotNet.SqlServer.csproj --configuration Release --no-build --no-restore --output ./artifacts/nuget-check
rm -rf ./artifacts/nuget-check
```

- When updating NuGet package references, regenerate lockfiles with `dotnet restore --force-evaluate` and re-run `python3 -B scripts/check-nuget-lockfiles.py`.
- Building `tests/RxDBDotNet.Tests` invokes `RxDBDotNet.TestModelGenerator` before `CoreCompile`, which regenerates `tests/RxDBDotNet.Tests/Model/GraphQLTestModel.cs`. Avoid committing line-ending-only diffs on that generated file when the GraphQL schema did not change.

### Unit, Property (`CsCheck`), and Docker Integration Tests

Fast non-Docker unit and `CsCheck` property tests:

```bash
dotnet test tests/RxDBDotNet.Tests/RxDBDotNet.Tests.csproj --configuration Release --no-build \
  --filter "FullyQualifiedName~ReplicationPropertyTests|FullyQualifiedName~CheckpointDateTimeTypeTests|FullyQualifiedName~CheckpointPrecisionExecutionTests|FullyQualifiedName~CustomSubscriptionResolverTests|FullyQualifiedName~PushPayloadNonNullDataTests|FullyQualifiedName~DocumentExtensionsTests"
```

Full test suite (requires a running Docker daemon for `[Collection("DockerSetup")]` SQL Server 2022 `rxdbdotnet_test_db` on `127.0.0.1:1445` and Redis `rxdbdotnet_test_redis` on `127.0.0.1:3333`; set `DOCKER_HOST` if using a non-default socket such as Colima):

```bash
rm -rf tests/RxDBDotNet.Tests/TestResults
dotnet test tests/RxDBDotNet.Tests/RxDBDotNet.Tests.csproj \
  --configuration Release \
  --no-build \
  --collect:"XPlat Code Coverage" \
  --settings coverlet.runsettings
python3 -B scripts/check_coverage.py
```

### Formal Verification (TLA+ / TLC)

```bash
python3 -B -m unittest scripts/test_check_tla.py
./scripts/check_tla.sh
```

`./scripts/check_tla.sh` downloads and SHA-256-verifies pinned `tlaplus/tlaplus` `v1.7.4` `tla2tools.jar`, runs TLC deterministically (`-workers 1 -fp 0 -seed 1`) with deadlock checking enabled on `Protocol.cfg`, and confirms all five `Finding*.cfg` contract-boundary counterexamples fail on their exact expected safety or liveness properties.

### Example Client Build

```bash
cd example/livedocs-client
npm ci
npm run build
```

## Verification & Formal-Methods Rules

- **100% True Public-API-Only Coverage:** Maintain `100.00%` line and `100.00%` branch coverage (zero partial branches) across both `src/RxDBDotNet` and `src/RxDBDotNet.SqlServer`, enforced fail-closed by `python3 -B scripts/check_coverage.py` and Codecov (`target: 100%`, `threshold: 0%`). All tests must drive behavior strictly through public GraphQL, HTTP/WebSocket, configuration, and provider APIs—never by instantiating internal/resolver/scalar implementation classes directly or mocking `IResolverContext`. Zero `InternalsVisibleTo` and zero `[ExcludeFromCodeCoverage]` attributes are permitted in `src/`; remove unreachable or dead code rather than faking coverage.
- **Red/Green TDD for bug fixes:** Write a failing reproduction test in the appropriate layer (unit, `CsCheck` property, or real SQL Server/Redis integration test) before changing production code, observe the red failure, implement the fix, and verify green.
- **Real infrastructure for integration behavior:** Never replace SQL Server or Redis integration coverage with custom in-memory SQL or broker emulators. Use `[Collection("DockerSetup")]` for database pagination, concurrency, and live Redis subscription tests.
- **Deterministic property tests:** `CsCheck` tests must pin deterministic seeds (`seed: "..."`, `threads: 1`) and include reachability witnesses asserting every modeled edge case actually executed.
- **Keep TLA+ synchronized with protocol code:** Any change to checkpoint ordering/precision, push conflict detection, authorization ordering, or subscription filtering MUST update `formal/replication-protocol/RxDBReplicationCore.tla` / `RxDBReplicationProtocol.tla` (and `TraceValidation.tla`/configs/docs as needed) and pass `./scripts/check_tla.sh`.

## Public OSS Hygiene & Releases

- **Public repository hygiene:** Never commit secrets, tokens, private hostnames, machine-local absolute paths, or proprietary references anywhere in code, tests, docs, commits, or PR descriptions.
- **Signed Conventional Commits:** Sign all commits (`git commit -S`). PR titles must follow [Conventional Commits](https://www.conventionalcommits.org/) because pull requests are squash-merged into `main`.
- **Release discipline:** Releases follow [Semantic Versioning 2.0.0](https://semver.org/). Update `<Version>` in both `src/RxDBDotNet/RxDBDotNet.csproj` and `src/RxDBDotNet.SqlServer/RxDBDotNet.SqlServer.csproj` and add a matching `## [X.Y.Z]` section in `CHANGELOG.md` via PR before pushing a signed annotated `vX.Y.Z` tag. Pushing `v*` triggers `.github/workflows/release.yml`, which re-runs `ci.yml`, validates `<Version>` across both packages and `CHANGELOG.md`, packs deterministic `.nupkg`/`.snupkg` for both `RxDBDotNet` and `RxDBDotNet.SqlServer` + `SHA256SUMS.txt`, attests build provenance, publishes both packages to NuGet.org, and creates the GitHub Release.

## Local Workflow Skills

- `.agents/skills/rxdb-dotnet-verification/SKILL.md`: End-to-end local verification checklist before opening or updating a PR.
- `.agents/skills/rxdb-dotnet-formal-verification/SKILL.md`: TLA+/TLC specification, counterexample, and runner workflow.
- `.agents/skills/rxdb-dotnet-release/SKILL.md`: SemVer release preparation, signed tagging, and post-publish verification runbook.
