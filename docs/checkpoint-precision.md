# Checkpoint Precision & Tie-Tolerant Pagination

RxDB's checkpoint-iteration pull protocol relies on strict, lossless ordering across pages. This guide explains how RxDBDotNet preserves full sub-millisecond `.NET` / SQL Server timestamp precision via the `ReplicationCheckpointDateTime` scalar, traverses exact timestamp ties with `(UpdatedAt, Id)`, and what clients must do to stay convergent.

## Why Millisecond Truncation Breaks Pull Termination

`.NET` `DateTimeOffset` and SQL Server `datetimeoffset(7)` store timestamps with **100-nanosecond tick precision** (seven fractional-second digits, for example `2026-03-31T12:02:01.4900045Z`).

Hot Chocolate's built-in `DateTime` scalar truncates outputs to **three fractional-second digits** (milliseconds: `2026-03-31T12:02:01.490Z`). If a pull checkpoint loses those final four fractional digits:

1. Server stores document `D` with `UpdatedAt = 2026-03-31T12:02:01.4900045Z`.
2. Pull 1 returns `[D]` with a truncated checkpoint `2026-03-31T12:02:01.490Z`.
3. Pull 2 sends `checkpoint.updatedAt = 2026-03-31T12:02:01.490Z` (`...4900000Z`).
4. Server evaluates `d.UpdatedAt > checkpoint.UpdatedAt` -> `...4900045 > ...4900000` is **still true**.
5. Pull 2 re-delivers `[D]` with the exact same truncated checkpoint forever—an infinite non-terminating pull loop.

This exact failure mode is mechanically reproduced by `formal/replication-protocol/FindingTruncatedCheckpoint.cfg` (`EventualPullTermination` violation).

## The `ReplicationCheckpointDateTime` Scalar

In `v2.0.0`, `Checkpoint.UpdatedAt` is bound explicitly to `RxDBDotNet.Types.CheckpointDateTimeType`, registered in the GraphQL schema as the **`ReplicationCheckpointDateTime`** scalar:

```graphql
scalar ReplicationCheckpointDateTime

type Checkpoint {
  lastDocumentId: UUID
  updatedAt: ReplicationCheckpointDateTime
}

input WorkspaceInputCheckpoint {
  lastDocumentId: ID
  updatedAt: ReplicationCheckpointDateTime
}
```

Key design properties:

- **Exact 7-digit output**: UTC values serialize as `yyyy-MM-ddTHH:mm:ss.fffffffZ`; non-UTC offsets serialize as `yyyy-MM-ddTHH:mm:ss.fffffffzzz`.
- **Scoped exclusively to checkpoints**: Document `UpdatedAt` fields remain on Hot Chocolate's standard `DateTime` scalar so existing client document schemas, parsers, and UI formatting stay unchanged.
- **Backward-compatible 3-digit input parsing**: `CheckpointDateTimeType` inherits Hot Chocolate's ISO-8601 parsing and accepts legacy 3-digit millisecond checkpoint inputs (such as persisted client checkpoints created under `v1.x`) as well as full 7-digit checkpoints.
- **Fail-closed validation**: Malformed timestamps are rejected during both `TryDeserialize` and `ParseLiteral`.

## Tie-Tolerant `(UpdatedAt, Id)` Traversal

Even with 7-digit timestamp precision, multiple documents can share the exact same `UpdatedAt` (for example bulk inserts, coarse system clocks, or multi-document atomic transactions). `QueryResolver<TDocument>.PullDocumentsAsync` breaks ties deterministically using `(UpdatedAt, Id.ToString())`:

```csharp
query = query.Where(d =>
    d.UpdatedAt > checkpointUpdatedAt ||
    (d.UpdatedAt == checkpointUpdatedAt &&
     d.Id != checkpointLastDocumentId &&
     d.Id.ToString().CompareTo(checkpointLastDocumentId.ToString()) > 0));

var orderedQuery = query
    .Filter(context)
    .OrderBy(d => d.UpdatedAt)
    .ThenBy(d => d.Id.ToString())
    .Take(limit);
```

Pagination guarantees:

1. **Deterministic tie traversal**: When a tie group spans multiple pages (for example 250 documents with identical `datetimeoffset(7)` values pulled with `limit: 100`), each page advances cleanly through the tie group without skipping or duplicating documents.
2. **Strict checkpoint monotonicity**: Every non-empty pull sets `checkpoint = { updatedAt: documents[^1].UpdatedAt, lastDocumentId: documents[^1].Id }`.
3. **Unchanged checkpoint echo on empty pages**: When no further documents match, `QueryResolver<TDocument>` returns `documents: []` and echoes the incoming `checkpoint` verbatim (or `{ updatedAt: null, lastDocumentId: null }` on an empty initial pull).
4. **SQL translation**: Comparing `d.Id.ToString()` via `CompareTo` and sorting with `.ThenBy(d => d.Id.ToString())` translates cleanly in Entity Framework Core / SQL Server.

> **SQL collation note:** Ensure your database column and `Guid` string comparison collation sort canonical hyphenated GUID strings consistently with `ORDER BY` (standard SQL Server `uniqueidentifier` cast to string or ordinal/case-insensitive ASCII hex sorting matches across `WHERE` and `ORDER BY`).

## Client Contract: Echo `response.checkpoint` Verbatim

To preserve lossless checkpoint iteration, RxDB clients **must**:

1. **Treat `response.checkpoint` as an opaque resume token** and pass `{ lastDocumentId, updatedAt }` verbatim into the next `pull{Document}` request.
2. **Never derive `checkpoint.updatedAt` from `documents[last].updatedAt`**: Document `updatedAt` uses the standard 3-digit `DateTime` scalar, whereas `response.checkpoint.updatedAt` carries full 7-digit `ReplicationCheckpointDateTime` precision.
3. **Never round-trip `checkpoint.updatedAt` through JavaScript `new Date(...).toISOString()`**: JavaScript `Date` has millisecond precision and strips the final 4 fractional digits, re-introducing the non-terminating pull loop.
4. **Map the scalar in GraphQL code generators**: If you use `@graphql-codegen/cli` with `strictScalars: true`, add `ReplicationCheckpointDateTime: 'string'` to your scalar map:

```typescript
// codegen.ts
scalars: {
  DateTime: 'string',
  ReplicationCheckpointDateTime: 'string',
  UUID: 'string',
}
```

## Further Reading

- [Formal Verification](formal-verification.md) — TLA+ proof of `CheckpointMonotonicity`, `NoSkippedDocumentAcrossTies`, `EventualPullTermination`, and the `FindingTruncatedCheckpoint.cfg` counterexample.
- [Migrating from v1 to v2](migration-v1-to-v2.md) — Upgrade steps for existing `v1.x` GraphQL schemas and clients.
