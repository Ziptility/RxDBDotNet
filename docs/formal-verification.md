# Formal Verification & Property Testing

Replication protocols fail in subtle interleavings: concurrent pushes racing on the same document, mixed-operation authorization batches, MVCC snapshot-isolation commits, and sub-millisecond checkpoint boundaries. RxDBDotNet combines **exhaustive TLA+/TLC model checking** with **deterministic `CsCheck` property-based tests** and **real SQL Server + Redis integration tests**.

## TLA+ Protocol Specification

The executable formal specification lives in [`formal/replication-protocol/RxDBReplicationProtocol.tla`](../formal/replication-protocol/RxDBReplicationProtocol.tla) (see [`formal/replication-protocol/README.md`](../formal/replication-protocol/README.md) for the full operator-level breakdown).

### Modeled System & Caller Profiles

`RxDBReplicationProtocol.tla` models a committed server store, a monotonic server clock, in-flight `MutationResolver` push transactions, checkpoint-iterating pulls (`PageSize = 1` to stress every tie boundary), and FIFO topic-filtered subscription streams across five concurrent caller profiles:

| Caller | Permissions | Subscription Scope | Protocol Role |
| :--- | :--- | :--- | :--- |
| `unauth` | `{}` | `{}` (denied) | Probes an unauthorized conflict-triggering push (`AssumedMasterState = null` against existing doc `1`); statically excluded from pull and subscribe |
| `reader` | `{"Read"}` | `{"t1"}` | Paginates from the initial zero checkpoint with `PageSize = 1` across exact `UpdatedAt` ties and consumes topic `"t1"` stream events |
| `creator` | `{"Read", "Create"}` | `{}` | Submits a mixed-operation batch `[Create(3), SoftDelete(1)]` to verify batch write authorization atomicity |
| `writerA` | `{"Read", "Create", "Update", "Delete"}` | `{"t2"}` | Pushes a multi-row batch `[Create(3), Update(1)]` creating a dynamic timestamp tie, retries conflicts, pulls to convergence, and consumes topic `"t2"` events |
| `writerB` | `{"Read", "Create", "Update", "Delete"}` | `{}` | Nondeterministically targets doc `1` (same-document conflict/concurrency race) or doc `2` on topic `"t2"` (disjoint concurrent commit and topic filtering) |

### Verified Safe Configuration (`Protocol.cfg`)

[`formal/replication-protocol/Protocol.cfg`](../formal/replication-protocol/Protocol.cfg) configures all five behavioral parameters to their safe `v2.0.0` settings (`EnforceReadBeforeCategorize = TRUE`, `EnforceUpfrontBatchAuth = TRUE`, `PersistenceMode = "OCC"`, `TimestampMode = "AtCommit"`, `CheckpointPrecision = "Full"`, `PageSize = 1`) with `CHECK_DEADLOCK TRUE` and exhaustively verifies:

#### Safety Invariants

| Invariant | Guarantee |
| :--- | :--- |
| `TypeOK` | All store documents, checkpoints, transactions, and subscription queues stay within well-typed domains. |
| `NoUnauthorizedDisclosure` | Callers lacking `Operation.Read` never learn stored server documents through pull, push conflict payloads, or subscriptions; authorized subscribers only receive events matching their topic scope. |
| `NoPartialBatchWrite` | Any push batch failing write authorization executes zero mutating `IDocumentService<TDocument>` calls (`stagedWrites = <<>>`). |
| `NoLostCommittedUpdate` | Concurrent pushes never silently overwrite a committed version different from the version checked during categorization (`baseVer = prevVer`). |
| `CheckpointMonotonicity` | Every non-empty `QueryResolver<TDocument>.PullDocumentsAsync` response strictly advances `(UpdatedAt, Id)`, and every empty response echoes the input checkpoint unchanged. |
| `NoSkippedDocumentAcrossTies` | Paginated pulls across exact `UpdatedAt` tie groups spanning multiple pages deliver every committed document at or behind the client checkpoint without skipping. |

#### Liveness Properties (Under Weak Fairness)

| Property | Guarantee |
| :--- | :--- |
| `EventualPullTermination` | Checkpoint iteration over a quiescent store always terminates without infinite boundary re-delivery. |
| `EventualClientConvergence` | Authorized writers retrying push conflicts finish their commits and every pulling client eventually converges to the authoritative server master state. |

### Contract-Boundary Counterexamples (`Finding*.cfg`)

Five companion configurations each relax **exactly one** parameter from `Protocol.cfg` to mechanically prove that TLC catches the exact corresponding protocol hazard and to clearly delineate library vs. host vs. client responsibilities:

| Configuration | Relaxed Parameter | Expected TLC Violation | Exit Code | Responsibility & Mitigation |
| :--- | :--- | :--- | :---: | :--- |
| `FindingConflictLeak.cfg` | `EnforceReadBeforeCategorize = FALSE` | `NoUnauthorizedDisclosure` | `12` | **Enforced by `RxDBDotNet` (`MutationResolver<TDocument>`):** Authorizes `Operation.Read` before `CategorizeDocumentsAsync` / `GetDocumentByIdAsync`. |
| `FindingPartialBatch.cfg` | `EnforceUpfrontBatchAuth = FALSE` | `NoPartialBatchWrite` | `12` | **Enforced by `RxDBDotNet` (`MutationResolver<TDocument>`):** Authorizes all required batch write operations (`Create`, `Update`, `Delete`) before invoking any mutating service method. |
| `FindingTOCTOU.cfg` | `PersistenceMode = "UnprotectedTOCTOU"` | `NoLostCommittedUpdate` | `12` | **Closed for SQL Server by `RxDBDotNet.SqlServer`** (`RowVersion` capture/OCC + `ExecutePushAsync` + `DocumentConcurrencyException` -> clean RxDB conflicts, verified in `SqlServerConcurrencyAndVisibilityTests`); custom providers for other databases must enforce equivalent OCC or serialized/row-locked transactions. |
| `FindingCommitOrder.cfg` | `TimestampMode = "BeforeCommit"` | `NoSkippedDocumentAcrossTies` | `12` | **Closed for SQL Server by `RxDBDotNet.SqlServer`** (RCSI `RowVersion < MIN_ACTIVE_ROWVERSION()` pull visibility + DB-side `SYSDATETIMEOFFSET()` timestamps, verified in `SqlServerConcurrencyAndVisibilityTests`); custom MVCC providers for other databases must enforce equivalent commit-order visibility/timestamps. |
| `FindingTruncatedCheckpoint.cfg` | `CheckpointPrecision = "TruncatedMs"` | `EventualPullTermination` (`ClientPull` cycle) | `13` | **`RxDBDotNet` scalar (`ReplicationCheckpointDateTime`) + Client contract:** Server emits 7-digit checkpoints; clients must echo `response.checkpoint` verbatim without millisecond truncation. |

## Running TLC Locally

Prerequisites:

- **JDK 17 or later** (`java` on `PATH`)
- `curl` and either `sha256sum` or `shasum`

Run the script self-tests and full model-checking suite from the repository root:

```bash
python3 -B -m unittest scripts/test_check_tla.py
./scripts/check_tla.sh
```

[`scripts/check_tla.sh`](../scripts/check_tla.sh) automatically downloads `tlaplus/tlaplus` `v1.7.4` `tla2tools.jar` to `${XDG_CACHE_HOME:-$HOME/.cache}/rxdbdotnet/tla2tools-v1.7.4.jar` (overridable via `TLA2TOOLS_CACHE` as a non-symlink regular file path), verifies its pinned SHA-256 digest fail-closed before invoking Java, enforces deadlock checking (`CHECK_DEADLOCK TRUE` in `Protocol.cfg` and never `FALSE` in `Finding*.cfg`), runs TLC deterministically (`-workers 1 -fp 0 -seed 1`) using per-invocation disposable temporary `-metadir` and isolated `-Djava.io.tmpdir` / `TMPDIR` directories (failing closed if temporary-directory creation fails and leaving zero `states/` or extracted standard-module files behind), and verifies `Protocol.cfg` completes with `"Model checking completed. No error has been found."` plus all five `Finding*.cfg` counterexamples trigger their exact expected violations.

## TLC Trace Validation Against Live Runtime Runs

Model checking alone verifies the abstract TLA+ protocol model; **TLC trace validation** closes the spec-to-code gap by replaying real transition traces captured from live `RxDBDotNet` and `RxDBDotNet.SqlServer` runs directly through TLC against the shared operators and safety invariants in [`formal/replication-protocol/RxDBReplicationCore.tla`](../formal/replication-protocol/RxDBReplicationCore.tla) and [`formal/replication-protocol/TraceValidation.tla`](../formal/replication-protocol/TraceValidation.tla) (see [`formal/replication-protocol/README.md`](../formal/replication-protocol/README.md#tlc-trace-validation-tracevalidationtla) for the complete diagnostic event list and validator CLI options).

- **Zero-overhead-when-disabled hooks:** `RxDBDotNet.Diagnostics.ReplicationDiagnostics` (`"RxDBDotNet.Replication"`) and `RxDBDotNet.SqlServer.SqlServerReplicationDiagnostics` (`"RxDBDotNet.SqlServer.Replication"`) emit strongly-typed immutable diagnostic payloads only when a `DiagnosticListener` observer is attached (keeping `ReplicationDiagnostics.CurrentPushId` `null` when disabled).
- **Representative validated scenarios (`tests/RxDBDotNet.Tests/TraceValidation/`):** Tie-group 7-digit pulls, push read-authorization denial, mixed-batch partial-write denial, deterministic concurrent `RowVersion` TOCTOU barrier races + retry, SQL Server RCSI `MIN_ACTIVE_ROWVERSION()` pull visibility, and topic-filtered + unfiltered subscriptions.
- **Verified Lean 4 trace validator (`tools/rxdb-verify/`, `rxdb-verify tla-trace`):** Replaces Python trace validation with a pure stdlib Lean `v4.37.1` CLI whose seven core verification sub-contracts (`RxDBVerifyCore`) are formally specified, blind-compared, owner-confirmed, proved, and checked for compiled-IR reachability (`executed=7`) in [`tools/rxdb-verify/specification/`](../tools/rxdb-verify/specification/confirmation.md), audited by `regula` (`standard-logical`), locked to `0` comments (`lean-no-comments`), and documented in [`tools/rxdb-verify/specification/tcb-audit.md`](../tools/rxdb-verify/specification/tcb-audit.md).
- **Fail-closed negative regression checks:** `TlaTraceValidationTests` mutates live recorded traces (injecting lost committed updates, unauthorized disclosures, partial batch writes, out-of-scope subscription deliveries, and truncated checkpoints) and asserts `rxdb-verify tla-trace` + TLC rejects each tampered trace on its exact expected invariant; `RxdbVerifyCliBoundaryTests` (`tests/RxDBDotNet.Tests/TraceValidation/RxdbVerifyCliBoundaryTests.cs`) exercises every unproved `RxDBVerifyCLI` perimeter guard individually (symlinks including trailing-slash `--spec-dir/`, tampered JAR SHA-256, 10 MiB / 5,000-event / depth-128 JSON / duplicate-key / invalid UTF-8 / malformed-schema bounds, large-domain stack safety, missing, non-executable, or exit-126/127 wrapper `java` exit `2`, per-invocation `java.io.tmpdir` isolation, fail-closed temp-directory creation exit `2`, concurrent TLC safety, CLI flag conflicts, and exit `1` on unexpected or mismatched TLC outcomes). CI runs `RXDB_REQUIRE_TLC_TRACE_VALIDATION=1` inline in `build-and-test-pr` with Java 17 and SHA-256-verified `tla2tools-v1.7.4.jar`.

First run the Lean 4 `tools/rxdb-verify/` build and formal-verification gates (`lake`, `regula`, `lean-intent`, and `no-comments`) documented in [`formal/replication-protocol/README.md`](../formal/replication-protocol/README.md#tlc-trace-validation-tracevalidationtla) and cache pinned `tla2tools.jar` via `./scripts/check_tla.sh`, then run the trace-validation and CLI-boundary test suite locally (the filter below includes Docker-backed `SqlServerTlaTraceValidationTests`—use `FullyQualifiedName~TraceValidation.TlaTraceValidationTests|FullyQualifiedName~RxdbVerifyCliBoundaryTests` for non-Docker tests only):

```bash
RXDB_REQUIRE_TLC_TRACE_VALIDATION=1 dotnet test tests/RxDBDotNet.Tests/RxDBDotNet.Tests.csproj \
  --configuration Release \
  --filter "FullyQualifiedName~TraceValidation"
```

Set `RXDB_TRACE_OUTPUT_DIR=/path/to/dir` during `dotnet test` to export valid recorded NDJSON traces for standalone validation with `tools/rxdb-verify/.lake/build/bin/rxdb-verify tla-trace <trace.ndjson>`.

## Property-Based Testing (`CsCheck`)

Alongside TLA+, [`tests/RxDBDotNet.Tests/ReplicationPropertyTests.cs`](../tests/RxDBDotNet.Tests/ReplicationPropertyTests.cs) runs deterministic seeded `CsCheck` property tests directly against the real Hot Chocolate execution pipeline and `RxDBDotNet` resolvers:

1. **`ReplicationCheckpointDateTime` lossless round-trip & fail-closed GraphQL parsing**: Samples arbitrary `DateTimeOffset` values across years `1..9999`, leap days, sub-millisecond ticks, UTC and non-UTC offsets, and malformed timestamp inputs strictly through the public GraphQL `pull*` execution pipeline (wire serialization, string and CLR `DateTimeOffset` variables, and inline GraphQL literals).
2. **`QueryResolver<TDocument>` tie-tolerant pagination oracle**: Generates dense timestamp tie clusters, sub-millisecond same-millisecond clusters, empty stores, page sizes `1..8`, and GraphQL `where` filters, verifying exact-once delivery, strict `(UpdatedAt, Id)` order, strict checkpoint monotonicity, and bounded termination.
3. **`MutationResolver<TDocument>` security & atomicity oracle**: Generates 8-bit stacked-policy permission masks across authenticated and unauthenticated principals, mixed create/update/soft-delete/conflict/null/empty batches, and both read-protected and write-only schemas—verifying zero disclosure on read denial, zero partial writes on mixed-batch write denial, whole-batch abort on conflicts, stacked-policy AND evaluation, non-null payload arrays, and server-side `UpdatedAt` stamping.

Every `CsCheck` property pins a deterministic seed (`threads: 1`) and asserts reachability witnesses so edge-case generators cannot silently regress to vacuous passes. Run them quickly without Docker:

```bash
dotnet test tests/RxDBDotNet.Tests/RxDBDotNet.Tests.csproj \
  --configuration Release \
  --filter "FullyQualifiedName~ReplicationPropertyTests"
```
