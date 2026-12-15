---
name: rxdb-dotnet-verification
description: End-to-end local verification runbook for Ziptility/RxDBDotNet covering lockfile, secret, 100% coverage, Python hygiene, and workflow guards, Release build and NuGet pack, unit/CsCheck/Docker integration tests, TLA+/TLC model checking, and example client verification.
---

# RxDBDotNet Verification Runbook

Run every applicable gate from the repository root before opening or updating a pull request in `Ziptility/RxDBDotNet`.

## Prerequisites

- `.NET 8.0 SDK` (`dotnet --info`, pinned via `global.json`)
- `python3` (`3.11+`)
- `java` (`JDK 17+`, required for `./scripts/check_tla.sh` and TLC trace validation)
- `node` (`22.x`) and `npm` (required for `scripts/test_triage_workflow.py` and `example/livedocs-client`)
- Docker-compatible container runtime (required for `[Collection("DockerSetup")]` integration tests; export `DOCKER_HOST` if using a non-default socket)

## 1. Repository Hygiene & Workflow Guards

Run every guard command listed under step 1 of [CONTRIBUTING.md](../../../CONTRIBUTING.md#local-verification) (requires `python3` and `node` `22.x`).

If NuGet package references changed, regenerate lockfiles with `dotnet restore --force-evaluate` before running the bijection guard.

## 2. Locked Restore, Release Build, and NuGet Pack

```bash
dotnet restore --locked-mode
dotnet build --configuration Release --no-restore
dotnet pack src/RxDBDotNet/RxDBDotNet.csproj \
  --configuration Release \
  --no-build \
  --no-restore \
  --output ./artifacts/nuget-check
dotnet pack src/RxDBDotNet.SqlServer/RxDBDotNet.SqlServer.csproj \
  --configuration Release \
  --no-build \
  --no-restore \
  --output ./artifacts/nuget-check
rm -rf ./artifacts/nuget-check
```

- All warnings and Roslyn/Roslynator/Meziantou/AsyncFixer/SecurityCodeScan diagnostics are errors (`TreatWarningsAsErrors=true`, `AnalysisMode=All`).
- Confirm `dotnet pack` succeeds cleanly for both `RxDBDotNet` and `RxDBDotNet.SqlServer` (validating that both root `README.md` and `src/RxDBDotNet.SqlServer/README.md` package properly as `<PackageReadmeFile>`).
- If `tests/RxDBDotNet.Tests/Model/GraphQLTestModel.cs` shows only line-ending drift after build, restore it:

```bash
if git diff --quiet --ignore-cr-at-eol -- tests/RxDBDotNet.Tests/Model/GraphQLTestModel.cs; then
  git checkout -- tests/RxDBDotNet.Tests/Model/GraphQLTestModel.cs
fi
```

## 3. Unit, Property (`CsCheck`), and Docker Integration Tests

### Fast Non-Docker Unit & Property Tests

```bash
dotnet test tests/RxDBDotNet.Tests/RxDBDotNet.Tests.csproj \
  --configuration Release \
  --no-build \
  --filter "FullyQualifiedName~ReplicationPropertyTests|FullyQualifiedName~CheckpointDateTimeTypeTests|FullyQualifiedName~CheckpointPrecisionExecutionTests|FullyQualifiedName~CustomSubscriptionResolverTests|FullyQualifiedName~SubscriptionTopicFilteringTests|FullyQualifiedName~PushPayloadNonNullDataTests|FullyQualifiedName~DocumentExtensionsTests"
```

### Full Test Suite & 100% Coverage Gate (SQL Server 2022 + Redis Containers)

Ensure Docker is running (`docker info`), clear stale `TestResults`, run the complete suite with coverage across both `RxDBDotNet` and `RxDBDotNet.SqlServer`, and run the fail-closed `100.00%` line & branch coverage gate:

```bash
rm -rf tests/RxDBDotNet.Tests/TestResults
dotnet test tests/RxDBDotNet.Tests/RxDBDotNet.Tests.csproj \
  --configuration Release \
  --no-build \
  --collect:"XPlat Code Coverage" \
  --settings coverlet.runsettings
python3 -B scripts/check_coverage.py
```

- `scripts/check_coverage.py` fails closed if line or branch coverage drops below `100.00%` in either `src/RxDBDotNet/` or `src/RxDBDotNet.SqlServer/`, if either package is missing from `coverage.info`, or if any `InternalsVisibleTo` or `[ExcludeFromCodeCoverage]` appears in `src/` or root MSBuild `*.props`/`*.targets` files.
- Tests must exercise only the public API surface (never direct resolver/scalar instantiation or mocked `IResolverContext`). Remove unreachable dead code instead of adding implementation-detail tests.
- If an earlier run changed the example database schema, recreate the reusable `rxdbdotnet_test_db` and `rxdbdotnet_test_redis` containers before re-running.

## 4. TLA+ / TLC & Lean 4 Formal Verification

```bash
python3 -B -m unittest scripts/test_check_tla.py
./scripts/check_tla.sh
(cd tools/rxdb-verify && lake build --wfail && lake build --wfail rxdb-verify && lake lint)
(cd tools/rxdb-verify/specification && lake build --wfail && lake lint && \
  lake exe lean-intent/lean-intent check --parent .. \
    --exclude-module RxDBVerifyCore.Iso8601 \
    --exclude-module RxDBVerifyCore.CliPath \
    --exclude-module RxDBVerifyCore.TlaIdent \
    --exclude-module RxDBVerifyCore.Compress \
    --exclude-module RxDBVerifyCore.AssumedVersion \
    --exclude-module RxDBVerifyCore.TlcOutcome \
    --strict --no-awaiting --require-confirmation)
no-comments check --base-ref origin/main --bootstrap
```

Verify `Protocol.cfg` passes with zero errors, all five `Finding*.cfg` counterexample configurations report their expected invariant or temporal property violations, and all Lean 4 `tools/rxdb-verify/` gates (`regula`, `lean-intent` `executed=7`, `0` comments) pass. See `.agents/skills/rxdb-dotnet-formal-verification/SKILL.md` for running live runtime trace validation (`RXDB_REQUIRE_TLC_TRACE_VALIDATION=1`).

## 5. Example Client Build & Dependency Audit

Run whenever `example/livedocs-client/`, GraphQL schema contracts, or client examples change:

```bash
cd example/livedocs-client
npm ci
npm run build
npm audit --audit-level=high
```

## 6. Pre-Commit Sanity Check

- Confirm `git status` has zero untracked build/test/TLC artifacts (`artifacts/`, `TestResults/`, `states/`).
- Confirm zero machine-local paths or sensitive strings appear in `git diff`.
- Commit signed (`git commit -S`) with a Conventional Commits subject line.
