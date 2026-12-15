---
name: rxdb-dotnet-formal-verification
description: TLA+, TLC, and Lean 4 formal-verification runbook for Ziptility/RxDBDotNet covering RxDBReplicationCore.tla, RxDBReplicationProtocol.tla, Protocol.cfg, all five Finding*.cfg contract-boundary counterexamples, TraceValidation.tla, ./scripts/check_tla.sh, and tools/rxdb-verify/ (rxdb-verify tla-trace).
---

# RxDBDotNet Formal Verification Runbook (TLA+ / TLC)

Use this runbook whenever inspecting, modifying, or verifying the formal replication protocol specification or TLC trace validation under `formal/replication-protocol/`.

## Prerequisites

- `java` (JDK 17 or later on `PATH`)
- `curl` and `sha256sum` or `shasum`
- `lean` / `lake` (pinned in `tools/rxdb-verify/lean-toolchain`) and `no-comments` (for `tools/rxdb-verify/` verification)
- `python3` (for `scripts/test_check_tla.py`)

## Specification Files

All model-checking and trace-validation modules share core operators in `RxDBReplicationCore.tla`:

- `formal/replication-protocol/RxDBReplicationCore.tla`: Shared pure TLA+ protocol operators (checkpoint ordering, tie-tolerant pull pagination, push conflict categorization, batch write authorization) and shared safety invariant predicates, extended by both `RxDBReplicationProtocol.tla` and `TraceValidation.tla`.
- `formal/replication-protocol/RxDBReplicationProtocol.tla`: Concurrent protocol model covering pull pagination across exact timestamp ties, push conflict detection and retries, upfront batch write authorization, soft-delete tombstones, and topic-filtered live subscriptions.
- `formal/replication-protocol/Protocol.cfg`: Verified safe configuration (`EnforceReadBeforeCategorize = TRUE`, `EnforceUpfrontBatchAuth = TRUE`, `PersistenceMode = "OCC"`, `TimestampMode = "AtCommit"`, `CheckpointPrecision = "Full"`, `PageSize = 1`, `CHECK_DEADLOCK TRUE`).
  - Safety invariants: `TypeOK`, `NoUnauthorizedDisclosure`, `NoPartialBatchWrite`, `NoLostCommittedUpdate`, `CheckpointMonotonicity`, `NoSkippedDocumentAcrossTies`.
  - Liveness properties (under weak fairness): `EventualPullTermination`, `EventualClientConvergence`.
- Five single-relaxation contract-boundary counterexamples:
  - `FindingConflictLeak.cfg`: Relaxes `EnforceReadBeforeCategorize = FALSE` -> expects invariant violation `NoUnauthorizedDisclosure` (exit code `12`).
  - `FindingPartialBatch.cfg`: Relaxes `EnforceUpfrontBatchAuth = FALSE` -> expects invariant violation `NoPartialBatchWrite` (exit code `12`).
  - `FindingTOCTOU.cfg`: Relaxes `PersistenceMode = "UnprotectedTOCTOU"` -> expects invariant violation `NoLostCommittedUpdate` (exit code `12`).
  - `FindingCommitOrder.cfg`: Relaxes `TimestampMode = "BeforeCommit"` -> expects invariant violation `NoSkippedDocumentAcrossTies` (exit code `12`).
  - `FindingTruncatedCheckpoint.cfg`: Relaxes `CheckpointPrecision = "TruncatedMs"` -> expects temporal violation `EventualPullTermination` with a `ClientPull` cycle (exit code `13`).
- `formal/replication-protocol/TraceValidation.tla` and `TraceValidation.cfg`: TLC trace-validation wrapper replaying recorded runtime NDJSON traces (via Lean 4 `tools/rxdb-verify/.lake/build/bin/rxdb-verify tla-trace`) with `CHECK_DEADLOCK TRUE`, `TraceTypeOK`, all five protocol safety invariants, and `TraceReachedEnd`. See `formal/replication-protocol/README.md` for diagnostic hooks and CLI flags.

## Running Verification

From the repository root:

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

What `./scripts/check_tla.sh` guarantees:

1. Downloads `tlaplus/tlaplus` `v1.7.4` `tla2tools.jar` into `${XDG_CACHE_HOME:-$HOME/.cache}/rxdbdotnet/tla2tools-v1.7.4.jar` (overridable via `TLA2TOOLS_CACHE`) and verifies its pinned SHA-256 checksum fail-closed before invoking Java.
2. Verifies `Protocol.cfg` explicitly declares `CHECK_DEADLOCK TRUE` and no `Finding*.cfg` disables deadlock checking.
3. Runs TLC deterministically (`-workers 1 -fp 0 -seed 1`) into a disposable temporary `-metadir` so zero `states/` artifacts pollute the working tree.
4. Confirms `Protocol.cfg` completes with `"Model checking completed. No error has been found."` and every `Finding*.cfg` triggers its exact expected violation.

To run live runtime TLC trace validation locally (after `./scripts/check_tla.sh` caches `tla2tools.jar`; requires Docker for `SqlServerTlaTraceValidationTests`, or use `FullyQualifiedName~TraceValidation.TlaTraceValidationTests` for non-Docker tests only):

```bash
RXDB_REQUIRE_TLC_TRACE_VALIDATION=1 dotnet test tests/RxDBDotNet.Tests/RxDBDotNet.Tests.csproj \
  --configuration Release \
  --filter "FullyQualifiedName~TlaTraceValidationTests"
```

## Updating the Model Safely

When changing `src/RxDBDotNet/` or `src/RxDBDotNet.SqlServer/` protocol, authorization, checkpoint, or subscription semantics:

1. Update shared operators or safety predicates in `formal/replication-protocol/RxDBReplicationCore.tla` and model/trace transitions in `RxDBReplicationProtocol.tla` / `TraceValidation.tla` (plus `tools/rxdb-verify/` if trace schema or actions change).
2. Never disable deadlock checking (`CHECK_DEADLOCK TRUE` must remain enforced) and never weaken an invariant just to make TLC pass.
3. Keep `Protocol.cfg`, all `Finding*.cfg` files, and `TraceValidation.cfg` aligned with the specification modules.
4. If adding a new failure mode or contract boundary, add a matching `Finding*.cfg`, register it in `scripts/check_tla.sh` (with unit test coverage in `scripts/test_check_tla.py`), and document it in `formal/replication-protocol/README.md` and `docs/formal-verification.md`.
5. Re-run `python3 -B -m unittest scripts/test_check_tla.py`, `./scripts/check_tla.sh`, the `tools/rxdb-verify/` Lean 4 gates, and `RXDB_REQUIRE_TLC_TRACE_VALIDATION=1` trace-validation tests before committing.
