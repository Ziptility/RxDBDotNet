# RxDBDotNet Replication Protocol Formal Specification (TLA+)

This directory contains the formal [TLA+](https://lamport.azurewebsites.net/tla/tla.html) specification and TLC model-checking configurations for the `RxDBDotNet` replication protocol.

## Purpose

The RxDB replication protocol combines concurrent push conflict detection, `(UpdatedAt, Id)` checkpoint pagination across timestamp ties, soft-delete tombstones, multi-operation batch authorization, and live topic-filtered subscription delivery. Exhaustive TLC model checking complements unit and integration tests by verifying every protocol interleaving in a bounded state space and cleanly separating:

1. **Library-enforced guarantees** implemented by `RxDBDotNet` (`QueryResolver<TDocument>`, `MutationResolver<TDocument>`, `SubscriptionResolver<TDocument>`, `AuthorizationHelper`, and `ReplicationCheckpointDateTime`).
2. **Host persistence contracts** required of custom `IDocumentService<TDocument>` implementations.
3. **Client protocol contracts** required of RxDB GraphQL replication clients.

## Model Architecture (`RxDBReplicationProtocol.tla`)

The specification models five distinct caller profiles interacting concurrently with a committed server store, a monotonic server clock, in-flight `MutationResolver` push transactions, and FIFO live subscription streams:

| Caller | Permissions | Subscription Scope | Protocol Role |
| :--- | :--- | :--- | :--- |
| `unauth` | `{}` | `{}` (denied) | Probes unauthorized `Pull`, `Subscribe`, and conflict-triggering `Push` (`AssumedMasterState = null` against an existing document) |
| `reader` | `{"Read"}` | `{"t1"}` | Paginates from the initial zero checkpoint with `PageSize = 1` across exact `UpdatedAt` ties and receives topic-`"t1"` subscription updates |
| `creator` | `{"Read", "Create"}` | `{}` | Submits a mixed-operation batch `[Create(3), SoftDelete(1)]` to test batch write authorization atomicity |
| `writerA` | `{"Read", "Create", "Update", "Delete"}` | `{"t2"}` | Pushes a multi-row atomic batch `[Create(3), Update(1)]` (creating a dynamic timestamp tie), retries conflicts, pulls to convergence, and receives topic-`"t2"` subscription updates |
| `writerB` | `{"Read", "Create", "Update", "Delete"}` | `{}` | Nondeterministically targets either document `1` (`SoftDelete`, exercising same-document write concurrency and conflict retry) or document `2` (`Update` on topic `"t2"`, exercising concurrent disjoint-document commits and topic filtering) |

### Protocol Parameters

All safe and counterexample configurations share `RxDBReplicationProtocol.tla` as a single source of truth via five behavioral constants:

- `EnforceReadBeforeCategorize` (`TRUE` / `FALSE`): Whether `MutationResolver<TDocument>.PushDocumentsAsync` authorizes `Operation.Read` before `CategorizeDocumentsAsync` calls `IDocumentService<TDocument>.GetDocumentByIdAsync`.
- `EnforceUpfrontBatchAuth` (`TRUE` / `FALSE`): Whether `ApplyChangesAsync` authorizes every required write operation (`Create`, `Update`, `Delete`) across a batch before invoking any mutating `IDocumentService<TDocument>` method.
- `PersistenceMode` (`"OCC"` / `"UnprotectedTOCTOU"`): Whether `IDocumentService<TDocument>.SaveChangesAsync` enforces serialized transactions or optimistic concurrency control against the version read during categorization.
- `TimestampMode` (`"AtCommit"` / `"BeforeCommit"`): Whether `UpdatedAt` is assigned monotonically at transaction commit visibility order vs. stamped prior to `SaveChangesAsync` under MVCC snapshot isolation.
- `CheckpointPrecision` (`"Full"` / `"TruncatedMs"`): Whether clients persist and echo the full-precision `ReplicationCheckpointDateTime` (7 fractional-second digits) vs. a 3-digit millisecond-truncated resume key.

## Verified Safe Configuration (`Protocol.cfg`)

`Protocol.cfg` enables all safe v2.0.0 settings (`EnforceReadBeforeCategorize = TRUE`, `EnforceUpfrontBatchAuth = TRUE`, `PersistenceMode = "OCC"`, `TimestampMode = "AtCommit"`, `CheckpointPrecision = "Full"`) with `PageSize = 1` and `CHECK_DEADLOCK TRUE`.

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
| `FindingConflictLeak.cfg` | `EnforceReadBeforeCategorize = FALSE` | `NoUnauthorizedDisclosure` | **Enforced by `RxDBDotNet` v2.0.0:** `MutationResolver` authorizes configured `Operation.Read` policies before calling `CategorizeDocumentsAsync` / `GetDocumentByIdAsync`, preventing conflict-response disclosure. |
| `FindingPartialBatch.cfg` | `EnforceUpfrontBatchAuth = FALSE` | `NoPartialBatchWrite` | **Enforced by `RxDBDotNet` v2.0.0:** `MutationResolver` evaluates all required write operations (`Create`, `Update`, `Delete`) across a push batch before invoking any mutating `IDocumentService<TDocument>` method. |
| `FindingTOCTOU.cfg` | `PersistenceMode = "UnprotectedTOCTOU"` | `NoLostCommittedUpdate` | **Host `IDocumentService<TDocument>` contract:** Because `CategorizeDocumentsAsync` reads documents before `SaveChangesAsync` commits, host services must protect writes with optimistic concurrency tokens (for example EF Core concurrency checks / SQL rowversion) or serializable/row-locked transactions and surface concurrency conflicts rather than blind last-write overwrites. |
| `FindingCommitOrder.cfg` | `TimestampMode = "BeforeCommit"` | `NoSkippedDocumentAcrossTies` | **Host `IDocumentService<TDocument>` contract:** Under MVCC / snapshot isolation (such as SQL Server RCSI or PostgreSQL), stamping `UpdatedAt` before commit lets a later-stamped transaction commit first and advance a pull checkpoint past an earlier-stamped uncommitted row. Host persistence layers requiring strict zero-skip pagination under concurrent writes should assign monotonic commit-order timestamps (or serialize commits / apply a commit-lag watermark) at commit time. |
| `FindingTruncatedCheckpoint.cfg` | `CheckpointPrecision = "TruncatedMs"` | `EventualPullTermination` | **Enforced by `RxDBDotNet` v2.0.0 + client contract:** `RxDBDotNet` v2.0.0 serializes checkpoints via 7-digit `ReplicationCheckpointDateTime`. Clients must treat `response.checkpoint` as an opaque resume token and echo it verbatim rather than reconstructing checkpoints from millisecond-truncated `Date` values, which causes non-terminating re-delivery of sub-millisecond boundary documents. |

## Running Verification Locally

Prerequisites:

- JDK 17 or later (`java` on `PATH`)
- `curl` and either `sha256sum` or `shasum`

Run the full verification suite (safe model + all five contract-boundary counterexamples):

```bash
./scripts/check_tla.sh
```

The script automatically downloads `tlaplus/tlaplus` `v1.7.4` `tla2tools.jar` into `${XDG_CACHE_HOME:-$HOME/.cache}/rxdbdotnet/tla2tools-v1.7.4.jar`, verifies its pinned SHA-256 checksum fail-closed before executing Java, stores temporary TLC metadata in a disposable temporary directory (leaving zero `states/` artifacts in the working tree), and verifies both `Protocol.cfg` and all five `Finding*.cfg` counterexamples.

Optional environment variables:

- `TLA2TOOLS_JAR`: Path to a local `tla2tools.jar` (still SHA-256 verified fail-closed against `v1.7.4`).
- `TLA2TOOLS_CACHE`: Override the default cached jar file path.
- `TLC_WORKERS`: Override TLC `-workers` (defaults to `auto`).
