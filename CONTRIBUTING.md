# Contributing to RxDBDotNet

Thank you for your interest in contributing to **RxDBDotNet**! This guide covers how to set up your environment, run local verification, and submit pull requests.

> **Using a coding agent or looking for exact repository contracts?** See [AGENTS.md](AGENTS.md) and the runbooks under `.agents/skills/`.

## Code of Conduct

All participants are expected to uphold our [Code of Conduct](CODE_OF_CONDUCT.md).

## Prerequisites

- **.NET 8.0 SDK** (`global.json` pins the minimum SDK version)
- **Python 3.10+** (for repository hygiene and workflow guard scripts)
- **JDK 17+** (for TLA+/TLC formal verification via `./scripts/check_tla.sh` and inline TLC trace validation)
- **Lean 4** (pinned in `tools/rxdb-verify/lean-toolchain`, for building and verifying `rxdb-verify`)
- **Docker** (or a compatible container runtime, for SQL Server & Redis integration tests and the example app)
- **Node.js 22+ & npm** (for workflow tests in `scripts/test_triage_workflow.py` and `example/livedocs-client`)

## Development Workflow

1. Fork `Ziptility/RxDBDotNet` and clone your fork.
2. Create a short-lived branch from `main`.
3. For bug fixes, write a failing reproduction test first (Red/Green TDD) in the appropriate test layer (unit, `CsCheck` property, or real SQL Server/Redis integration test).
4. Implement your change and update relevant documentation (`README.md`, `docs/`, `CHANGELOG.md`, XML doc comments).
5. If your change affects replication protocol, checkpointing, authorization, or subscription semantics, update the TLA+ specification under `formal/replication-protocol/` (`RxDBReplicationCore.tla`, `RxDBReplicationProtocol.tla`, and `TraceValidation.tla`/configs/docs as needed) and verify with `./scripts/check_tla.sh`, the Lean 4 `tools/rxdb-verify/` gates, and `RXDB_REQUIRE_TLC_TRACE_VALIDATION=1 dotnet test`.
6. Sign every commit (`git commit -S`) — branch protection on `main` enforces signed commits.
7. Open a pull request against `main` using a [Conventional Commits](https://www.conventionalcommits.org/) title (e.g., `feat: ...`, `fix: ...`, `docs: ...`, `fix!: ...` for breaking changes). Pull requests are squash-merged, so the PR title becomes the commit message on `main`, and pull requests from forks or non-maintainer authors require maintainer approval on the current `HEAD` commit (see [GOVERNANCE.md](GOVERNANCE.md#merge--quality-gates)).

## Local Verification

Run these checks from the repository root before opening or updating a pull request:

```bash
# 1. NuGet lockfile bijection, tracked-secret, coverage gate, Python hygiene, and workflow guards
python3 -B -m unittest scripts/test_check_nuget_lockfiles.py
python3 -B scripts/check-nuget-lockfiles.py
python3 -B -m unittest scripts/test_check_tracked_secrets.py
python3 -B scripts/check-tracked-secrets.py
python3 -B -m unittest scripts/test_check_coverage.py
python3 -B -m unittest scripts/test_check_python_hygiene.py
python3 -B scripts/check-python-hygiene.py
python3 -B -m unittest scripts/test_workflows_security.py
python3 -B -m unittest scripts/test_triage_workflow.py

# 2. Locked restore, zero-warning Release build, and NuGet pack check
dotnet restore --locked-mode
dotnet build --configuration Release --no-restore
dotnet pack src/RxDBDotNet/RxDBDotNet.csproj --configuration Release --no-build --no-restore --output ./artifacts/nuget-check
dotnet pack src/RxDBDotNet.SqlServer/RxDBDotNet.SqlServer.csproj --configuration Release --no-build --no-restore --output ./artifacts/nuget-check
rm -rf ./artifacts/nuget-check

# 3. Run the test suite with coverage and enforce 100.00% line & branch coverage (requires Docker for SQL Server & Redis)
rm -rf tests/RxDBDotNet.Tests/TestResults
dotnet test tests/RxDBDotNet.Tests/RxDBDotNet.Tests.csproj \
  --configuration Release \
  --no-build \
  --collect:"XPlat Code Coverage" \
  --settings coverlet.runsettings
python3 -B scripts/check_coverage.py

# 4. Formal protocol verification (TLA+ / TLC and Lean 4 rxdb-verify)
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
```

If you changed `example/livedocs-client`:

```bash
cd example/livedocs-client
npm ci
npm run build
```

If you added or updated NuGet package references, regenerate `packages.lock.json` files with `dotnet restore --force-evaluate` and re-run `python3 -B scripts/check-nuget-lockfiles.py`.

## Coding & Testing Standards

- Follow the formatting and Roslyn analyzer rules in `.editorconfig`.
- Compiler warnings and analyzer diagnostics are treated as errors (`TreatWarningsAsErrors=true`, `AnalysisMode=All`, `Nullable=enable`).
- Keep `QueryResolver<TDocument>`, `MutationResolver<TDocument>`, and `SubscriptionResolver<TDocument>` free of constructor injection per Hot Chocolate `13.x` resolver DI rules.
- **100% True Public-API-Only Coverage:** All changes must maintain `100.00%` line and `100.00%` branch coverage across both `src/RxDBDotNet` and `src/RxDBDotNet.SqlServer` (`python3 -B scripts/check_coverage.py` and Codecov `100%` target). Drive tests exclusively through public GraphQL, HTTP/WebSocket, configuration, and provider APIs—never against internal implementation details, with zero `InternalsVisibleTo` and zero `[ExcludeFromCodeCoverage]` in `src/` or root MSBuild `*.props`/`*.targets`. Remove unreachable dead code instead of working around coverage.
- Prefer real SQL Server and Redis integration tests (`[Collection("DockerSetup")]`) over custom mock database or broker emulators, and use deterministic seeded `CsCheck` property tests for protocol and serialization invariants.
- Never commit secrets, tokens, or machine-local absolute paths.

## Governance & Security

- Review [GOVERNANCE.md](GOVERNANCE.md) for maintainership, breaking-change approval, and release policies.
- **Do not report security vulnerabilities in public issues.** Follow [SECURITY.md](SECURITY.md) to submit a private vulnerability report.
