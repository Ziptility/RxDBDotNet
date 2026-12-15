# RxDBDotNet Replication Protocol Formal Specification (TLA+)

This directory contains the formal [TLA+](https://lamport.azurewebsites.net/tla/tla.html) specification and TLC model-checking configurations for the `RxDBDotNet` replication protocol.

## Purpose

The RxDB replication protocol combines concurrent push conflict detection, `(UpdatedAt, Id)` checkpoint pagination across timestamp ties, soft-delete tombstones, multi-operation batch authorization, and live topic-filtered subscription delivery. Exhaustive TLC model checking complements unit and integration tests by verifying every protocol interleaving in a bounded state space and cleanly separating:

1. **Library-enforced guarantees** implemented in `RxDBDotNet` (`QueryResolver<TDocument>`, `MutationResolver<TDocument>` upfront `Operation.Read` and `AuthorizeBatchWritesAsync`, customizable `SubscriptionResolver<TDocument>`, `AuthorizationHelper`, `DefaultEventPublisher`, and the 7-digit `ReplicationCheckpointDateTime` scalar).
2. **Host persistence contracts** required of custom `IDocumentService<TDocument>` implementations.
3. **Client protocol contracts** required of RxDB GraphQL replication clients.

## Model Architecture (`RxDBReplicationProtocol.tla`)

The specification models five distinct caller profiles interacting concurrently with a committed server store, a monotonic server clock, in-flight `MutationResolver` push transactions, and FIFO live subscription streams:

| Caller | Permissions | Subscription Scope | Protocol Role |
| :--- | :--- | :--- | :--- |
| `unauth` | `{}` | `{}` (denied) | Probes an unauthorized conflict-triggering `Push` (`AssumedMasterState = null` against existing doc `1`) via `UnauthSecurityProbe`; `Pull` and `Subscribe` statically exclude `unauth` via `PullClients`/`Subscribers` and `"Read" \in ClientPerms(...)` (reflecting `GraphQLBuilderExtensions.AddReadAuthorizationIfNecessary` on Query/Subscription fields) |
| `reader` | `{"Read"}` | `{"t1"}` | Paginates from the initial zero checkpoint with `PageSize = 1` across exact `UpdatedAt` ties and receives topic-`"t1"` subscription updates |
| `creator` | `{"Read", "Create"}` | `{}` | Submits a mixed-operation batch `[Create(3), SoftDelete(1)]` to test batch write authorization atomicity |
| `writerA` | `{"Read", "Create", "Update", "Delete"}` | `{"t2"}` | Pushes a multi-row atomic batch `[Create(3), Update(1)]` (creating a dynamic timestamp tie), retries conflicts, pulls to convergence, and receives topic-`"t2"` subscription updates |
| `writerB` | `{"Read", "Create", "Update", "Delete"}` | `{}` | Nondeterministically targets either document `1` (`SoftDelete`, exercising same-document write concurrency and conflict retry) or document `2` (`Update` on topic `"t2"`, exercising concurrent disjoint-document commits and topic filtering) |

### Protocol Parameters

All safe and counterexample configurations share `RxDBReplicationProtocol.tla` as a single source of truth via five behavioral constants:

- `EnforceReadBeforeCategorize` (`TRUE` / `FALSE`): **Enforced by `RxDBDotNet` (`MutationResolver<TDocument>.PushDocumentsAsync`).** Authorizes configured `Operation.Read` policies before `CategorizeDocumentsAsync` calls `IDocumentService<TDocument>.GetDocumentByIdAsync`, preventing conflict-response disclosure.
- `EnforceUpfrontBatchAuth` (`TRUE` / `FALSE`): **Enforced by `RxDBDotNet` (`MutationResolver<TDocument>.AuthorizeBatchWritesAsync`).** Authorizes every required write operation (`Create`, `Update`, `Delete`) across a batch before invoking any mutating `IDocumentService<TDocument>` method.
- `PersistenceMode` (`"OCC"` / `"UnprotectedTOCTOU"`): **Enforced for SQL Server by `RxDBDotNet.SqlServer`; host `IDocumentService<TDocument>` contract for other databases.** Whether push persistence enforces optimistic concurrency control (`RowVersion` capture/apply + `ExecutePushAsync` + `DocumentConcurrencyException` conflict recovery) or serialized transactions against the version read during categorization.
- `TimestampMode` (`"AtCommit"` / `"BeforeCommit"`): **Enforced for SQL Server by `RxDBDotNet.SqlServer`; host `IDocumentService<TDocument>` contract for other databases.** Whether pull visibility and `UpdatedAt` preserve monotonic commit order vs. pre-commit stamping under MVCC snapshot isolation. `MutationResolver` (`ApplyChangesAsync` / `HandleDocumentUpdateAsync`) stamps `UpdatedAt = DateTimeOffset.UtcNow` before `SaveChangesAsync`; `RxDBDotNet.SqlServer` stamps DB-side `SYSDATETIMEOFFSET()` inside the active transaction and filters pulls with `[RowVersion] < MIN_ACTIVE_ROWVERSION()`, while custom MVCC providers on other databases must supply equivalent commit-order ordering or visibility watermarks.
- `CheckpointPrecision` (`"Full"` / `"TruncatedMs"`): **Enforced by `RxDBDotNet` (`ReplicationCheckpointDateTime`) + client contract.** Whether server serialization and client echo preserve full 7-digit checkpoint precision (`CheckpointDateTimeType` / `ReplicationCheckpointDateTime`) vs. a 3-digit millisecond-truncated resume key derived by a client.

### Implementation Linkage Notes

This specification reflects the `RxDBDotNet` `v2.0.0` replication protocol and records the exact modeling boundaries against `src/`:

- **Library-enforced authorization & checkpoint precision:** `MutationResolver<TDocument>` enforces upfront `Operation.Read` before `CategorizeDocumentsAsync` (`EnforceReadBeforeCategorize = TRUE`) and upfront all-operation write authorization in `AuthorizeBatchWritesAsync` (`EnforceUpfrontBatchAuth = TRUE`); `CheckpointDateTimeType` (`ReplicationCheckpointDateTime`) serializes checkpoints with 7 fractional-second digits (`CheckpointPrecision = "Full"` on the wire).
- **Pre-commit `UpdatedAt` stamping in core `MutationResolver` & SQL Server provider linkage:** Core `MutationResolver` assigns `UpdatedAt = DateTimeOffset.UtcNow` before `SaveChangesAsync` and delegates transactional execution to `IDocumentService<TDocument>.ExecutePushAsync` (catching `DocumentConcurrencyException` outside the transaction to return committed conflict rows). For SQL Server, `RxDBDotNet.SqlServer` (`SqlServerDocumentService`) satisfies both `PersistenceMode = "OCC"` (captured `RowVersion` `OriginalValue` + SQL `2627`/`2601` translation) and `TimestampMode = "AtCommit"` (RCSI `[RowVersion] < MIN_ACTIVE_ROWVERSION()` pull visibility + DB-side `SYSDATETIMEOFFSET()` inside the transaction), verified by `SqlServerConcurrencyAndVisibilityTests`. Custom `IDocumentService<TDocument>` implementations on other databases must supply equivalent OCC and commit-order visibility/timestamp guarantees.
- **Subscription topic-filtering granularity:** `PushCommit` in `RxDBReplicationProtocol.tla` filters events per document within a committed batch (`{ ev \in batchPayload : ev.topic \in ClientSubTopics(s) }`). Default `SubscriptionResolver<TDocument>` enforces this same per-document topic filtering directly on every non-empty `DocumentPullBulk<TDocument>`, yielding a new bulk containing only matching documents (preserving empty-batch checkpoint forwarding without mutating the shared broadcast bulk), while custom `SubscriptionResolver<TDocument>` subclasses can additionally enforce per-connection filtering via `IResolverContext`.
- **Unauthenticated probe scope:** `UnauthSecurityProbe` models only the unauthenticated `Push` conflict-disclosure probe; unauthorized `Pull` and `Subscribe` are excluded statically via `PullClients`/`Subscribers` and `"Read" \in ClientPerms(...)` to reflect HotChocolate field-level `AddReadAuthorizationIfNecessary` middleware.

## Verified Safe Configuration (`Protocol.cfg`)

`Protocol.cfg` verifies the safe `RxDBDotNet` `v2.0.0` settings (`EnforceReadBeforeCategorize = TRUE`, `EnforceUpfrontBatchAuth = TRUE`, `PersistenceMode = "OCC"`, `TimestampMode = "AtCommit"`, `CheckpointPrecision = "Full"`) with `PageSize = 1` and `CHECK_DEADLOCK TRUE`. Passing `Protocol.cfg` verifies the library-enforced invariants together with the documented host `IDocumentService<TDocument>` and client contracts.

### Safety Invariants

| Invariant | Guarantee |
| :--- | :--- |
| `TypeOK` | All store documents, checkpoints, transactions, and subscription queues stay within their well-typed domains. |
| `NoUnauthorizedDisclosure` | Callers lacking `Operation.Read` never learn stored server documents through pull, push conflict payloads, or subscriptions; authorized subscribers only ever receive events matching their subscribed topic scope. |
| `NoPartialBatchWrite` | Any push batch failing write authorization executes zero mutating `IDocumentService<TDocument>` calls (`stagedWrites = <<>>`). |
| `NoLostCommittedUpdate` | Concurrent pushes never silently overwrite a committed version different from the version checked during categorization (`baseVer = prevVer`). |
| `CheckpointMonotonicity` | Every non-empty `QueryResolver<TDocument>.PullDocumentsAsync` response strictly advances `(UpdatedAt, Id)`, and every empty response echoes the input checkpoint unchanged. |
| `NoSkippedDocumentAcrossTies` | Paginated pulls across exact `UpdatedAt` tie groups spanning multiple pages deliver every committed document at or behind the client checkpoint without skipping. |

### Liveness Properties (Under Weak Fairness)

| Property | Guarantee |
| :--- | :--- |
| `EventualPullTermination` | Checkpoint iteration over a quiescent store always terminates (`<>[]` all pulling clients reach `"CaughtUp"` without infinite boundary re-delivery). |
| `EventualClientConvergence` | Authorized writers retrying push conflicts finish their commits and every pulling client eventually converges to the authoritative server master state. |

## Documented Contract Boundaries (`Finding*.cfg`)

Each `Finding*.cfg` file relaxes **one** parameter from `Protocol.cfg` to mechanically prove that TLC catches the exact corresponding protocol hazard:

| Configuration | Relaxed Parameter | Violated Property | Responsibility & Mitigation |
| :--- | :--- | :--- | :--- |
| `FindingConflictLeak.cfg` | `EnforceReadBeforeCategorize = FALSE` | `NoUnauthorizedDisclosure` | **Enforced by `RxDBDotNet` (`MutationResolver<TDocument>.PushDocumentsAsync`):** Authorizes configured `Operation.Read` policies before calling `CategorizeDocumentsAsync` / `GetDocumentByIdAsync` to prevent conflict-response disclosure. |
| `FindingPartialBatch.cfg` | `EnforceUpfrontBatchAuth = FALSE` | `NoPartialBatchWrite` | **Enforced by `RxDBDotNet` (`MutationResolver<TDocument>.AuthorizeBatchWritesAsync`):** Evaluates all required write operations (`Create`, `Update`, `Delete`) across a push batch before invoking any mutating `IDocumentService<TDocument>` method. |
| `FindingTOCTOU.cfg` | `PersistenceMode = "UnprotectedTOCTOU"` | `NoLostCommittedUpdate` | **Closed for SQL Server by `RxDBDotNet.SqlServer`; host `IDocumentService<TDocument>` contract for other databases:** `SqlServerDocumentService` captures `RowVersion` during `GetDocumentByIdAsync`, applies it as EF Core `OriginalValue`, runs pushes inside a retrying `ReadCommitted` transaction via `ExecutePushAsync`, and converts `DbUpdateConcurrencyException` and SQL `2627`/`2601` duplicate-create races into `DocumentConcurrencyException` (returning winning committed rows as clean RxDB conflicts). Custom providers on other databases must enforce equivalent OCC or serialized/row-locked transactions. |
| `FindingCommitOrder.cfg` | `TimestampMode = "BeforeCommit"` | `NoSkippedDocumentAcrossTies` | **Closed for SQL Server by `RxDBDotNet.SqlServer`; host `IDocumentService<TDocument>` contract for other databases:** Under MVCC / snapshot isolation (such as SQL Server RCSI or PostgreSQL), stamping `UpdatedAt` before commit lets a later-stamped transaction commit first and advance a pull checkpoint past an earlier-stamped uncommitted row. `RxDBDotNet.SqlServer` closes this for SQL Server RCSI by filtering pulls with `[RowVersion] < MIN_ACTIVE_ROWVERSION()` and stamping `UpdatedAt = SYSDATETIMEOFFSET()` inside the active transaction; custom MVCC providers on other databases must override `UpdatedAt` at commit order or apply an equivalent visibility watermark. |
| `FindingTruncatedCheckpoint.cfg` | `CheckpointPrecision = "TruncatedMs"` | `EventualPullTermination` | **Enforced by `RxDBDotNet` (`ReplicationCheckpointDateTime`) + client contract:** `RxDBDotNet` serializes checkpoints via the 7-digit `ReplicationCheckpointDateTime` scalar (`CheckpointDateTimeType`). Clients must treat `response.checkpoint` as an opaque resume token and echo it verbatim rather than reconstructing checkpoints from millisecond-truncated `Date` values, which causes non-terminating re-delivery of sub-millisecond boundary documents. |

## Running Verification Locally

Prerequisites:

- JDK 17 or later (`java` on `PATH`)
- `curl` and either `sha256sum` or `shasum`

Run the full verification suite (safe model + all five contract-boundary counterexamples):

```bash
./scripts/check_tla.sh
```

The script automatically downloads `tlaplus/tlaplus` `v1.7.4` `tla2tools.jar` into `${XDG_CACHE_HOME:-$HOME/.cache}/rxdbdotnet/tla2tools-v1.7.4.jar`, verifies its pinned SHA-256 checksum fail-closed before executing Java, runs TLC deterministically (`-workers 1 -fp 0 -seed 1`) with deadlock checking enabled (`CHECK_DEADLOCK TRUE`) using a disposable temporary metadata directory (leaving zero `states/` artifacts in the working tree), and verifies both `Protocol.cfg` and all five `Finding*.cfg` counterexamples.

Optional environment variable:

- `TLA2TOOLS_CACHE`: Override the default cached jar path with a non-symlink regular file path (still SHA-256 verified fail-closed against `v1.7.4`).

## TLC Trace Validation (`TraceValidation.tla`)

To close the spec-to-code gap between `RxDBReplicationProtocol.tla` and the live C# runtime, shared protocol operators (checkpoint ordering, tie-tolerant pull pagination, push conflict categorization, and batch write authorization) and shared safety invariant predicates (`NoUnauthorizedDisclosureHold`, `NoPartialBatchWriteHold`, `NoLostCommittedUpdateHold`, and `NoSkippedDocumentAcrossTiesHold`, alongside `ComputePullOutcome.monoStepOk` for `CheckpointMonotonicity`) live in `RxDBReplicationCore.tla` and are extended by both `RxDBReplicationProtocol.tla` and `TraceValidation.tla`.

- **Opt-in runtime diagnostic listeners (zero overhead when disabled):**
  - `RxDBDotNet.Diagnostics.ReplicationDiagnostics` (`DiagnosticListener` `"RxDBDotNet.Replication"`) exposes `CurrentPushId` (`null` when disabled) and emits structured protocol transitions (`PullCompleted`, `PushAuthorizationFailed`, `PushCategorized`, `PushApplied`, `PushCommitted` after `ExecutePushAsync` or its fallback completes, `PushConcurrencyConflict`, `SubscriptionDelivered`) only when an observer subscribes.
  - `RxDBDotNet.SqlServer.SqlServerReplicationDiagnostics` (`DiagnosticListener` `"RxDBDotNet.SqlServer.Replication"`) emits post-commit SQL Server `SYSDATETIMEOFFSET()` timestamps + `RowVersion` snapshots (`PushCommitted`, before subscription publication) and concurrency transaction rollbacks (`PushRolledBack` on `rowversion` mismatches, missing-entity `DocumentConcurrencyException`, or duplicate-create unique-key conflicts).
- **Verified Lean 4 NDJSON-to-TLA+ validator (`tools/rxdb-verify/`, `rxdb-verify tla-trace`):** Pure stdlib Lean `v4.36.0` CLI whose seven core verification sub-contracts (`RxDBVerifyCore`: ISO-8601 100ns UTC tick parsing, canonical CLI/env path acceptance, safe TLA+ identifier acceptance, ordinal string compression, monotonic tick compression, assumed-version resolution with millisecond-aligned-only fallback, and TLC exit-code/diagnostic classification) are formally specified and proved in `tools/rxdb-verify/specification/` (`lean-intent` strict execution check `executed=7`, `regula standard-logical`, `0` Lean comments, and `hard-to-vary` `FORMAL_PROOF` TCB audit). Translates recorded NDJSON traces into a temporary `TraceData.tla` module and replays them through pinned `tla2tools.jar v1.7.4` (SHA-256 verified in pure Lean) against `TraceValidation.tla` / `TraceValidation.cfg` with `CHECK_DEADLOCK TRUE`, `TraceTypeOK`, all five protocol safety invariants, and `TraceReachedEnd`.
  - **CLI interface & exit codes:** Supports `tla-trace [--translate-only] [--spec-dir <dir>] [--tla-jar <jar>] [--expect-failure <Deadlock|TraceReachedEnd|InvariantName>] <trace.ndjson> ...`, `--help`/`-h`, and `--version`. Exits `0` on pass, `1` when TLC runs and disagrees with the expected outcome, and `2` fail-closed on CLI, path, symlink (including trailing-slash `--spec-dir/`), size/event-count, UTF-8/JSON/schema, SHA-256, or `java` availability/exec errors.
  - **Environment variables:** `TLA2TOOLS_CACHE` (overrides default `${XDG_CACHE_HOME:-$HOME/.cache}/rxdbdotnet/tla2tools-v1.7.4.jar`), `RXDB_VERIFY_BIN` (optional override for the compiled `rxdb-verify` binary used by .NET tests; defaults to `tools/rxdb-verify/.lake/build/bin/rxdb-verify` and builds via `lake build --wfail rxdb-verify` when absent), `RXDB_REQUIRE_TLC_TRACE_VALIDATION=1` (fails closed in .NET tests if `java` or cached `tla2tools.jar` is unavailable), and `RXDB_TRACE_OUTPUT_DIR` (exports valid recorded NDJSON traces during `dotnet test`).
- **Running Lean 4 gates and trace validation locally** (requires Lean `v4.36.0` per `tools/rxdb-verify/lean-toolchain`, `no-comments` per `tools/rxdb-verify/no-comments.pin`, and `./scripts/check_tla.sh` to cache pinned `tla2tools.jar`; `FullyQualifiedName~TraceValidation` runs `TlaTraceValidationTests`, `RxdbVerifyCliBoundaryTests`, and Docker-backed `SqlServerTlaTraceValidationTests`—use `FullyQualifiedName~TraceValidation.TlaTraceValidationTests|FullyQualifiedName~RxdbVerifyCliBoundaryTests` for non-Docker tests only):

```bash
(cd tools/rxdb-verify && lake build --wfail && lake build --wfail rxdb-verify && env -u REGULA_FULL lake lint)
(cd tools/rxdb-verify/specification && lake build --wfail && env -u REGULA_FULL lake lint && \
  lake exe lean-intent/lean-intent check --parent .. \
    --exclude-module RxDBVerifyCore.Iso8601 \
    --exclude-module RxDBVerifyCore.CliPath \
    --exclude-module RxDBVerifyCore.TlaIdent \
    --exclude-module RxDBVerifyCore.Compress \
    --exclude-module RxDBVerifyCore.AssumedVersion \
    --exclude-module RxDBVerifyCore.TlcOutcome \
    --strict --no-awaiting --require-confirmation)
no-comments check --base-ref origin/main --bootstrap
RXDB_REQUIRE_TLC_TRACE_VALIDATION=1 dotnet test tests/RxDBDotNet.Tests/RxDBDotNet.Tests.csproj \
  --configuration Release \
  --filter "FullyQualifiedName~TraceValidation"
```

Pass `--expect-failure <Deadlock|TraceReachedEnd|InvariantName>` to `tools/rxdb-verify/.lake/build/bin/rxdb-verify tla-trace` to confirm synthetic tampered traces (lost committed updates, unauthorized conflict disclosure, out-of-scope subscription delivery, partial batch writes, truncated checkpoints, or RCSI premature pulls) are rejected fail-closed by TLC.
