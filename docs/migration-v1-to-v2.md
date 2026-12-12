# Migrating from v1.x to v2.0.0

`RxDBDotNet` `v2.0.0` introduces security hardening, 7-digit checkpoint precision, customizable subscription resolvers, and protocol-compliant non-null error payloads while keeping `.NET 8.0` and Hot Chocolate `13.x` compatibility.

## Compatibility Summary

- **Runtime & GraphQL server**: Still targets `net8.0` and Hot Chocolate `13.x` (`13.9.21`).
- **Existing registration APIs preserved**: `AddMutationConventions()`, `AddReplication()`, and `AddReplicatedDocument<TDocument>()` remain intact.
- **New overload**: `AddReplicatedDocument<TDocument, TSubscriptionResolver>()` is available for custom subscription resolvers.

## Breaking Changes & Required Actions

### 1. `SubscriptionResolver<TDocument>.DocumentChangedStream` Now Accepts `IResolverContext`

- **What changed**: `SubscriptionResolver<TDocument>` was previously `public sealed` with an `internal` `DocumentChangedStream` method. In `v2.0.0`, it is a non-sealed base class with a `public virtual` `DocumentChangedStream` method whose signature adds `IResolverContext context`:

  ```csharp
  // v1.x (on public sealed class SubscriptionResolver<TDocument>)
  internal IAsyncEnumerable<DocumentPullBulk<TDocument>> DocumentChangedStream(
      ITopicEventReceiver eventReceiver,
      List<string>? topics,
      CancellationToken cancellationToken)

  // v2.0.0 (on public class SubscriptionResolver<TDocument>)
  public virtual IAsyncEnumerable<DocumentPullBulk<TDocument>> DocumentChangedStream(
      ITopicEventReceiver eventReceiver,
      List<string>? topics,
      IResolverContext context,
      CancellationToken cancellationToken)
  ```

- **Action required**:
  - If your application uses default `AddReplicatedDocument<TDocument>()` registrations without invoking `SubscriptionResolver<TDocument>` directly, **no code change is needed**.
  - If internal callers, tests (via `InternalsVisibleTo`), or reflection-based adapters invoke `DocumentChangedStream` directly, pass a non-null `IResolverContext`.
  - If you previously forked or wrapped subscription handling for per-connection tenant isolation, migrate to a `SubscriptionResolver<TDocument>` subclass registered via `AddReplicatedDocument<TDocument, TSubscriptionResolver>()` (see [Authentication and Subscriptions](authentication-and-subscriptions.md#custom-subscription-resolvers)).

### 2. New `ReplicationCheckpointDateTime` GraphQL Scalar

- **What changed**: `Checkpoint.UpdatedAt` and `{Document}InputCheckpoint.UpdatedAt` now use the `ReplicationCheckpointDateTime` scalar (`CheckpointDateTimeType`) instead of Hot Chocolate's `DateTime` scalar. Outputs emit seven fractional-second digits (`yyyy-MM-ddTHH:mm:ss.fffffffZ` or `zzz`). Document `UpdatedAt` fields remain on `DateTime`.
- **Backward compatibility**: The server continues to accept legacy 3-digit millisecond checkpoint strings sent by older clients.
- **Action required**:
  - Update exported GraphQL SDL files and regenerate typed GraphQL clients.
  - In TypeScript `@graphql-codegen/cli` setups with `strictScalars: true`, map `ReplicationCheckpointDateTime: 'string'` in `codegen.ts`.
  - Verify client pull handlers echo `response.checkpoint` verbatim without reconstructing `checkpoint.updatedAt` from `documents[last].updatedAt` or passing it through `new Date(...).toISOString()` (see [Checkpoint Precision](checkpoint-precision.md)).

### 3. Push Mutations Enforce `Operation.Read`, Upfront Batch Auth, and All Stacked Policies

Three authorization behaviors were hardened to close disclosure and partial-write hazards:

1. **`Operation.Read` now gates `push{Document}` mutations**:
   - **What changed**: If a document type registers any `Operation.Read` policy (`RequirePolicyToRead(...)` or `RequirePolicy(Operation.Read | ..., ...)`), `MutationResolver<TDocument>.PushDocumentsAsync` enforces all `Operation.Read` policies **before** looking up existing documents or returning early on empty batches.
   - **Why**: Push conflict responses return the current server document state; enforcing `Operation.Read` prevents unauthorized callers from reading documents via synthetic conflict pushes.
   - **Action required**: Confirm every principal permitted to push a document type also satisfies that document type's `Operation.Read` policies. Callers lacking `Operation.Read` now receive `UnauthorizedAccessError` (or `AuthenticationError` if unauthenticated) even on empty push batches.
2. **Upfront all-operation batch write authorization**:
   - **What changed**: For conflict-free mixed batches (`Create`, `Update`, soft `Delete`), `MutationResolver<TDocument>` authorizes **all** required write operations across the batch before calling any mutating `IDocumentService<TDocument>` method.
   - **Action required**: Mixed batches where a caller can create but cannot soft-delete now fail atomically with zero writes instead of partially staging creates before throwing.
3. **Stacked policies evaluate every matching requirement**:
   - **What changed**: `AuthorizationHelper.AuthorizeAsync` now evaluates **all** `PolicyRequirement` entries matching `(DocumentType, Operation)` and denies access if any fails (logical `AND`). Previously, only the first matching policy requirement was checked.
   - **Action required**: Audit any document registrations that call `RequirePolicy*` multiple times for the same operation and verify callers are expected to satisfy every registered policy.

### 4. Non-Null Push Payload Document Array on Mapped Errors

- **What changed**: `PushPayloadNonNullDataTypeInterceptor` ensures that when a mapped field error (`AuthenticationError`, `UnauthorizedAccessError`, or a custom exception in `DocumentOptions<TDocument>.Errors`) occurs during `push{Document}`, the payload's document conflict list returns an empty array `[]` instead of `null`.
- **Action required**:
  - Check `payload.errors?.length` (not `payload.<document> === null`) to detect push errors on the client.
  - Clients that already inspect `payload.errors` and pass `payload.<document> ?? []` to RxDB remain compatible and benefit from strict RxDB array compliance.

### 5. Example Stack Migrated from .NET Aspire to Docker Compose

- **What changed**: `example/LiveDocs.AppHost` and `example/LiveDocs.ServiceDefaults` were removed. The example stack now uses `example/docker-compose.yml` (SQL Server 2022 on `127.0.0.1:1146` and Redis 7 on `localhost:6380`) together with `dotnet run --project example/LiveDocs.GraphQLApi` (`http://localhost:5414/graphql`, `/health`).
- **Action required**: If you used the example solution scripts locally, switch to the Docker Compose quickstart in [README.md](../README.md#full-stack-example-application).

## Recommended Production Hardening

While upgrading to `v2.0.0`, review your custom `IDocumentService<TDocument>` implementation against the two host persistence contracts in [Security Model](security-model.md#host-persistence-contracts):

1. **Optimistic Concurrency Control (OCC)** or row-locked/serializable transactions to prevent TOCTOU lost updates under concurrent pushes.
2. **Monotonic commit-order `UpdatedAt` assignment** (or serialized commits / commit-lag pull watermark) if running on an MVCC database (SQL Server RCSI or PostgreSQL) with concurrent writers.

## Upgrade Checklist

- [ ] Upgrade `RxDBDotNet` NuGet package reference to `2.0.0`.
- [ ] Update any internal, test, or reflection-based direct calls to `SubscriptionResolver<TDocument>.DocumentChangedStream` to pass `IResolverContext` (and migrate any forked subscription wrappers to a `SubscriptionResolver<TDocument>` subclass).
- [ ] Audit `RequirePolicyToRead` and stacked `RequirePolicy*` rules so authorized writers satisfy all applicable policies.
- [ ] Update client error handlers to inspect `payload.errors` rather than checking for a `null` conflict array.
- [ ] Regenerate GraphQL client types, map `ReplicationCheckpointDateTime: 'string'`, and confirm clients echo `response.checkpoint` verbatim.
- [ ] Run your full server and client replication test suites against `v2.0.0`.
