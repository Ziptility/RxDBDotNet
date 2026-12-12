# RxDBDotNet Replication Protocol Formal Specification (TLA+)

This directory contains the formal [TLA+](https://lamport.azurewebsites.net/tla/tla.html) specification and TLC model-checking configurations for the `RxDBDotNet` replication protocol.

## Purpose

The RxDB replication protocol combines concurrent push conflict detection, `(UpdatedAt, Id)` checkpoint pagination across timestamp ties, soft-delete tombstones, multi-operation batch authorization, and live topic-filtered subscription delivery. Exhaustive TLC model checking complements unit and integration tests by verifying every protocol interleaving in a bounded state space and cleanly separating:

1. **Library-enforced guarantees** covering currently implemented `RxDBDotNet` components on `main` (`QueryResolver<TDocument>`, `MutationResolver<TDocument>`, customizable `SubscriptionResolver<TDocument>`, `AuthorizationHelper`, `DefaultEventPublisher`, and the 7-digit `ReplicationCheckpointDateTime` scalar) plus two **target `v2.0.0` library mitigations** specified by this model and tracked for `src/` (`EnforceReadBeforeCategorize` and `EnforceUpfrontBatchAuth`).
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

- `EnforceReadBeforeCategorize` (`TRUE` / `FALSE`): **Target `v2.0.0` library mitigation (pending in `src/` on `main`).** Whether `MutationResolver<TDocument>.PushDocumentsAsync` authorizes `Operation.Read` before `CategorizeDocumentsAsync` calls `IDocumentService<TDocument>.GetDocumentByIdAsync`. On current `main`, `PushDocumentsAsync` calls `CategorizeDocumentsAsync` without authorizing `Operation.Read`, and `GraphQLBuilderExtensions.ConfigureDocumentMutations` does not attach `AddReadAuthorizationIfNecessary` (`FALSE`).
- `EnforceUpfrontBatchAuth` (`TRUE` / `FALSE`): **Target `v2.0.0` library mitigation (pending in `src/` on `main`).** Whether `ApplyChangesAsync` authorizes every required write operation (`Create`, `Update`, `Delete`) across a batch before invoking any mutating `IDocumentService<TDocument>` method. On current `main`, `ApplyChangesAsync` authorizes per row and invokes `CreateDocumentAsync` before authorizing updates/deletes (`FALSE`).
- `PersistenceMode` (`"OCC"` / `"UnprotectedTOCTOU"`): Whether `IDocumentService<TDocument>.SaveChangesAsync` enforces serialized transactions or optimistic concurrency control against the version read during categorization.
- `TimestampMode` (`"AtCommit"` / `"BeforeCommit"`): Whether `UpdatedAt` is assigned monotonically at transaction commit visibility order vs. stamped prior to `SaveChangesAsync` under MVCC snapshot isolation. On current `main`, `MutationResolver` (`ApplyChangesAsync` / `HandleDocumentUpdateAsync`) stamps `UpdatedAt = DateTimeOffset.UtcNow` before calling `SaveChangesAsync`, so host `IDocumentService<TDocument>` implementations requiring `"AtCommit"` ordering must override `UpdatedAt` at commit time (or serialize commits / apply a commit-lag watermark).
- `CheckpointPrecision` (`"Full"` / `"TruncatedMs"`): **Implemented in `src/` (`ReplicationCheckpointDateTime`) + client contract.** Whether server serialization and client echo preserve full 7-digit checkpoint precision (`CheckpointDateTimeType` / `ReplicationCheckpointDateTime`) vs. a 3-digit millisecond-truncated resume key derived by a client.

### Current `src/` Linkage Notes

This specification defines the target `v2.0.0` replication protocol and makes the remaining gap between current `src/` on `main` and target `v2.0.0` explicit:

- **Planned `v2.0.0` mitigations pending in `src/`:** `EnforceReadBeforeCategorize = TRUE` and `EnforceUpfrontBatchAuth = TRUE` are target `v2.0.0` specifications not yet enforced in `MutationResolver<TDocument>`; current `src/` still exhibits the relaxed behaviors captured in `FindingConflictLeak.cfg` and `FindingPartialBatch.cfg`.
- **Implemented 7-digit checkpoint scalar:** `ReplicationCheckpointDateTime` (`CheckpointDateTimeType`) is implemented in `src/` on `main`; `FindingTruncatedCheckpoint.cfg` documents the client contract hazard when a client reconstructs its resume key from millisecond-truncated timestamps instead of echoing `response.checkpoint` verbatim.
- **Pre-commit `UpdatedAt` stamping in `MutationResolver`:** `MutationResolver` currently assigns `UpdatedAt = DateTimeOffset.UtcNow` before `SaveChangesAsync`, so host `IDocumentService<TDocument>` implementations must override `UpdatedAt` at commit time (or serialize commits / use a commit-lag watermark) to satisfy `TimestampMode = "AtCommit"`.
- **Subscription topic-filtering granularity:** `PushCommit` in `RxDBReplicationProtocol.tla` filters events per document within a committed batch (`{ ev \in batchPayload : ev.topic \in ClientSubTopics(s) }`). Default `SubscriptionResolver<TDocument>` evaluates `result.Documents.Exists(...)` at the whole `DocumentPullBulk` level and relies on `DefaultEventPublisher` publishing single-document bulks (`Documents = [changedDocument]`) to uphold per-document topic isolation (custom `SubscriptionResolver<TDocument>` subclasses can additionally enforce per-connection filtering via `IResolverContext`).
- **Unauthenticated probe scope:** `UnauthSecurityProbe` models only the unauthenticated `Push` conflict-disclosure probe; unauthorized `Pull` and `Subscribe` are excluded statically via `PullClients`/`Subscribers` and `"Read" \in ClientPerms(...)` to reflect HotChocolate field-level `AddReadAuthorizationIfNecessary` middleware.

## Verified Safe Configuration (`Protocol.cfg`)

`Protocol.cfg` verifies the **target `v2.0.0`** safe settings (`EnforceReadBeforeCategorize = TRUE`, `EnforceUpfrontBatchAuth = TRUE`, `PersistenceMode = "OCC"`, `TimestampMode = "AtCommit"`, `CheckpointPrecision = "Full"`) with `PageSize = 1` and `CHECK_DEADLOCK TRUE`. Passing `Protocol.cfg` verifies the target protocol design and contract assumptions; `EnforceReadBeforeCategorize` and `EnforceUpfrontBatchAuth` remain pending in `src/` on `main`.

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
| `FindingConflictLeak.cfg` | `EnforceReadBeforeCategorize = FALSE` | `NoUnauthorizedDisclosure` | **Target `RxDBDotNet` `v2.0.0` mitigation (pending in `src/` on `main`):** `MutationResolver` should authorize configured `Operation.Read` policies before calling `CategorizeDocumentsAsync` / `GetDocumentByIdAsync` to prevent conflict-response disclosure. On current `main`, `PushDocumentsAsync` calls `CategorizeDocumentsAsync` without authorizing `Operation.Read`. |
| `FindingPartialBatch.cfg` | `EnforceUpfrontBatchAuth = FALSE` | `NoPartialBatchWrite` | **Target `RxDBDotNet` `v2.0.0` mitigation (pending in `src/` on `main`):** `MutationResolver` should evaluate all required write operations (`Create`, `Update`, `Delete`) across a push batch before invoking any mutating `IDocumentService<TDocument>` method. On current `main`, `ApplyChangesAsync` authorizes per row and calls `CreateDocumentAsync` before authorizing updates/deletes. |
| `FindingTOCTOU.cfg` | `PersistenceMode = "UnprotectedTOCTOU"` | `NoLostCommittedUpdate` | **Host `IDocumentService<TDocument>` contract:** Because `CategorizeDocumentsAsync` reads documents before `SaveChangesAsync` commits, host services must protect writes with optimistic concurrency tokens (for example EF Core concurrency checks / SQL rowversion) or serializable/row-locked transactions and surface concurrency conflicts rather than blind last-write overwrites. |
| `FindingCommitOrder.cfg` | `TimestampMode = "BeforeCommit"` | `NoSkippedDocumentAcrossTies` | **Host `IDocumentService<TDocument>` contract:** Under MVCC / snapshot isolation (such as SQL Server RCSI or PostgreSQL), stamping `UpdatedAt` before commit lets a later-stamped transaction commit first and advance a pull checkpoint past an earlier-stamped uncommitted row. Because `MutationResolver` currently stamps `UpdatedAt = DateTimeOffset.UtcNow` before `SaveChangesAsync`, host persistence layers requiring strict zero-skip pagination under concurrent writes must override `UpdatedAt` with monotonic commit-order timestamps at commit time (or serialize commits / apply a commit-lag watermark). |
| `FindingTruncatedCheckpoint.cfg` | `CheckpointPrecision = "TruncatedMs"` | `EventualPullTermination` | **Implemented in `src/` (`ReplicationCheckpointDateTime`) + client contract:** `RxDBDotNet` serializes checkpoints via the 7-digit `ReplicationCheckpointDateTime` scalar (`CheckpointDateTimeType`). Clients must treat `response.checkpoint` as an opaque resume token and echo it verbatim rather than reconstructing checkpoints from millisecond-truncated `Date` values, which causes non-terminating re-delivery of sub-millisecond boundary documents. |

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

- `TLA2TOOLS_CACHE`: Override the default cached jar file path (still SHA-256 verified fail-closed against `v1.7.4`).
