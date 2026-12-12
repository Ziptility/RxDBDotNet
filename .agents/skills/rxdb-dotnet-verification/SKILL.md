---
name: rxdb-dotnet-verification
description: End-to-end local verification runbook for Ziptility/RxDBDotNet covering lockfile and secret guards, Release build and NuGet pack, unit/CsCheck/Docker integration tests, TLA+/TLC model checking, and example client verification.
---

# RxDBDotNet Verification Runbook

Run every applicable gate from the repository root before opening or updating a pull request in `Ziptility/RxDBDotNet`.

## Prerequisites

- `.NET 8.0 SDK` (`dotnet --info`, pinned via `global.json`)
- `python3` (`3.11+`)
- `java` (`JDK 17+`, required for `./scripts/check_tla.sh`)
- `node` (`22.x`) and `npm` (required for `example/livedocs-client`)
- Docker-compatible container runtime (required for `[Collection("DockerSetup")]` integration tests; export `DOCKER_HOST` if using a non-default socket)

## 1. Repository Hygiene Guards

Run both repository guard scripts and their unit tests:

```bash
python3 -B -m unittest scripts/test_check_nuget_lockfiles.py
python3 -B scripts/check-nuget-lockfiles.py
python3 -B -m unittest scripts/test_check_tracked_secrets.py
python3 -B scripts/check-tracked-secrets.py
```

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

### Full Test Suite (SQL Server 2022 + Redis Containers)

Ensure Docker is running (`docker info`), then run the complete suite (including `SqlServerConcurrencyAndVisibilityTests`, `SubscriptionTopicFilteringTests`, and `CustomSubscriptionResolverIntegrationTests`) with coverage:

```bash
dotnet test tests/RxDBDotNet.Tests/RxDBDotNet.Tests.csproj \
  --configuration Release \
  --no-build \
  --collect:"XPlat Code Coverage" \
  --settings coverlet.runsettings
```

If an earlier run changed the example database schema, recreate the reusable `rxdbdotnet_test_db` and `rxdbdotnet_test_redis` containers before re-running.

## 4. TLA+ / TLC Formal Verification

```bash
python3 -B -m unittest scripts/test_check_tla.py
./scripts/check_tla.sh
```

Verify `Protocol.cfg` passes with zero errors and all five `Finding*.cfg` counterexample configurations report their expected invariant or temporal property violations.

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
