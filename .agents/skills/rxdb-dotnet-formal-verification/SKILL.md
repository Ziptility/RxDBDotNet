---
name: rxdb-dotnet-formal-verification
description: TLA+ and TLC formal-verification runbook for Ziptility/RxDBDotNet covering RxDBReplicationProtocol.tla, Protocol.cfg, all five Finding*.cfg contract-boundary counterexamples, and ./scripts/check_tla.sh.
---

# RxDBDotNet Formal Verification Runbook (TLA+ / TLC)

Use this runbook whenever inspecting, modifying, or verifying the formal replication protocol specification under `formal/replication-protocol/`.

## Prerequisites

- `java` (JDK 17 or later on `PATH`)
- `curl` and `sha256sum` or `shasum`
- `python3` (for `scripts/test_check_tla.py`)

## Specification Files

All model-checking configurations share a single TLA+ specification:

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

## Running Verification

From the repository root:

```bash
python3 -B -m unittest scripts/test_check_tla.py
./scripts/check_tla.sh
```

What `./scripts/check_tla.sh` guarantees:

1. Downloads `tlaplus/tlaplus` `v1.7.4` `tla2tools.jar` into `${XDG_CACHE_HOME:-$HOME/.cache}/rxdbdotnet/tla2tools-v1.7.4.jar` (overridable via `TLA2TOOLS_CACHE`) and verifies its pinned SHA-256 checksum fail-closed before invoking Java.
2. Verifies `Protocol.cfg` explicitly declares `CHECK_DEADLOCK TRUE` and no `Finding*.cfg` disables deadlock checking.
3. Runs TLC deterministically (`-workers 1 -fp 0 -seed 1`) into a disposable temporary `-metadir` so zero `states/` artifacts pollute the working tree.
4. Confirms `Protocol.cfg` completes with `"Model checking completed. No error has been found."` and every `Finding*.cfg` triggers its exact expected violation.

## Updating the Model Safely

When changing `src/RxDBDotNet/` protocol, authorization, checkpoint, or subscription semantics:

1. Update `formal/replication-protocol/RxDBReplicationProtocol.tla` to reflect the new protocol transitions or invariants.
2. Never disable deadlock checking (`CHECK_DEADLOCK TRUE` must remain enforced) and never weaken an invariant just to make TLC pass.
3. Keep `Protocol.cfg` and all `Finding*.cfg` files aligned with the behavioral constants in `RxDBReplicationProtocol.tla`.
4. If adding a new failure mode or contract boundary, add a matching `Finding*.cfg`, register it in `scripts/check_tla.sh` (with unit test coverage in `scripts/test_check_tla.py`), and document it in `formal/replication-protocol/README.md` and `docs/formal-verification.md`.
5. Re-run both `python3 -B -m unittest scripts/test_check_tla.py` and `./scripts/check_tla.sh` before committing.
