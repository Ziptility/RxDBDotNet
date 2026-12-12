# Security Model

RxDBDotNet combines **library-enforced authorization and protocol invariants** with explicit **host `IDocumentService<TDocument>` persistence contracts**. Understanding both boundaries is essential for secure production deployments.

## Configuring Document Policies

Define standard ASP.NET Core authorization policies and bind them per document type via `DocumentOptions<TDocument>.Security`:

```csharp
builder.Services.AddAuthorizationBuilder()
    .AddPolicy("CanReadWorkspace", policy =>
        policy.RequireClaim("WorkspaceRole", "Reader", "Editor", "Admin"))
    .AddPolicy("CanWriteWorkspace", policy =>
        policy.RequireClaim("WorkspaceRole", "Editor", "Admin"))
    .AddPolicy("CanDeleteWorkspace", policy =>
        policy.RequireClaim("WorkspaceRole", "Admin"))
    .AddPolicy("TenantActive", policy =>
        policy.RequireClaim("TenantStatus", "Active"));

builder.Services
    .AddGraphQLServer()
    .AddAuthorization()
    .AddMutationConventions()
    .AddReplication()
    .AddReplicatedDocument<Workspace>(options =>
    {
        options.Security
            .RequirePolicyToRead("CanReadWorkspace")
            .RequirePolicyToRead("TenantActive")
            .RequirePolicy(Operation.Create | Operation.Update, "CanWriteWorkspace")
            .RequirePolicyToDelete("CanDeleteWorkspace")
            .RequirePolicy(Operation.Create | Operation.Update | Operation.Delete, "TenantActive");
    });
```

Available convenience methods on `DocumentSecurityOptions<TDocument>`:

- `RequirePolicyToRead(string policy)`
- `RequirePolicyToCreate(string policy)`
- `RequirePolicyToUpdate(string policy)`
- `RequirePolicyToDelete(string policy)`
- `RequirePolicy(Operation operations, string policy)` (accepts any `[Flags]` combination of `Operation.Read`, `Operation.Create`, `Operation.Update`, `Operation.Delete`, or `Operation.All`)

## Library-Enforced Guarantees

### 1. `Operation.Read` Enforced Before Push Categorization

In the RxDB replication protocol, a push conflict causes the server to return the authoritative stored document (`existing`) to the caller. Without a read check prior to conflict lookup, a caller who lacks read access could submit a synthetic `AssumedMasterState: null` push for a known document ID and exfiltrate the current server state via the conflict response (`FindingConflictLeak.cfg`).

RxDBDotNet prevents this in `MutationResolver<TDocument>.PushDocumentsAsync`:

- All configured `Operation.Read` policies are authorized **at the start of every `push{Document}` call**, before `CategorizeDocumentsAsync` invokes `IDocumentService<TDocument>.GetDocumentByIdAsync` and before returning early on null or empty batches.
- If the caller is unauthenticated, `AuthenticationException` is mapped to `AuthenticationError`. If authenticated but failing any read policy, `UnauthorizedAccessException` is mapped to `UnauthorizedAccessError`. Zero storage reads or writes occur.
- If no `Operation.Read` policy is configured for a document type, push mutations enforce only any configured `Create`, `Update`, or `Delete` policies.

### 2. Upfront All-Operation Batch Write Authorization

A single RxDB push batch can mix creates, updates, and soft deletes (`IsDeleted == true`). Checking authorization row-by-row inside a write loop risks invoking `CreateDocumentAsync` or `UpdateDocumentAsync` before failing on a later unauthorized delete (`FindingPartialBatch.cfg`).

RxDBDotNet prevents partial writes in `MutationResolver<TDocument>.ApplyChangesAsync`:

1. **Conflict detection runs first**: If any row in the batch conflicts with the server state, the entire batch aborts with zero mutating calls and returns the conflicting server documents.
2. **Upfront write-operation scan**: For conflict-free batches, `AuthorizeBatchWritesAsync` determines every required operation across the batch (`Operation.Create` if any creates exist, `Operation.Update` if any non-deleted updates exist, `Operation.Delete` if any updates have `IsDeleted == true`) and authorizes all of them **before** calling `CreateDocumentAsync`, `UpdateDocumentAsync`, `MarkAsDeletedAsync`, or `SaveChangesAsync`.
3. If any required write operation fails authorization, zero mutating `IDocumentService<TDocument>` methods are called.

### 3. Stacked Policies Evaluate All Matches

`AuthorizationHelper.AuthorizeAsync` collects **every** `PolicyRequirement` matching the `(DocumentType, Operation)` pair and evaluates them all sequentially. Access is granted only if every matching policy succeeds (logical `AND`). The same all-policy semantics apply to Hot Chocolate's `Authorize(...)` middleware attached to `pull{Document}` and `stream{Document}` fields for `Operation.Read`.

### 4. Non-Null Push Payload Arrays on Mapped Errors

Hot Chocolate's mutation conventions rewrite `push{Document}` into a `Push{Document}Payload` containing the document list field and an `errors` union list. By default, when a mapped exception (`AuthenticationException`, `UnauthorizedAccessException`, or a custom exception in `DocumentOptions<TDocument>.Errors`) is thrown, Hot Chocolate sets the payload's data field to `null`.

Because the RxDB protocol requires push responses to carry a conflict array rather than `null`, `PushPayloadNonNullDataTypeInterceptor` registers field middleware on every replication push payload's document field to coerce `null` to `[]` while leaving real conflict arrays and `errors` untouched.

### 5. Server-Authoritative Timestamp Overwriting

Per the [RxDB Replication Security guidelines](https://rxdb.info/replication.html#security), client clocks cannot be trusted. `MutationResolver<TDocument>` always overwrites `UpdatedAt = DateTimeOffset.UtcNow` on created, updated, and soft-deleted documents before calling `IDocumentService<TDocument>`. Any client-supplied `UpdatedAt` value is discarded.

### 6. Field-Level Read Authorization & Fail-Closed WebSocket Auth

- `pull{Document}` and `stream{Document}` attach Hot Chocolate `.Authorize(policy)` for every configured `Operation.Read` policy.
- `SubscriptionJwtAuthInterceptor` validates `ConnectionInit` JWT Bearer tokens across configured schemes (with dynamic OIDC key rotation) and closes rejected WebSocket sessions with `4403: Forbidden`. See [Authentication and Subscriptions](authentication-and-subscriptions.md).

## Host Persistence Contracts

Core `RxDBDotNet` is database-agnostic and delegates storage to `IDocumentService<TDocument>`. In `v2.0.0`, **SQL Server** is natively supported and tested via the companion **`RxDBDotNet.SqlServer`** package, which satisfies the OCC (`FindingTOCTOU.cfg`), RCSI commit-order visibility (`FindingCommitOrder.cfg`), and post-commit event publishing contracts out of the box while keeping core `RxDBDotNet` open for community-contributed providers on other databases.

Formal TLC verification ([Formal Verification](formal-verification.md)) establishes four host-side responsibilities required for end-to-end safety in production:

### 1. Optimistic Concurrency Control (OCC) or Serialized Transactions (`FindingTOCTOU.cfg`)

`MutationResolver<TDocument>` wraps `CategorizeDocumentsAsync` (`GetDocumentByIdAsync`) and `ApplyChangesAsync` (`SaveChangesAsync`) inside `IDocumentService<TDocument>.ExecutePushAsync(...)` (after `Operation.Read` succeeds) and catches `DocumentConcurrencyException` outside `ExecutePushAsync` to re-read committed server state and return clean RxDB conflict rows (never returning an empty conflict array after a rolled-back concurrency error). Without concurrency control, two concurrent push mutations reading the same version can both pass categorization, causing the second commit to silently overwrite the first (**TOCTOU lost update**).

**How `RxDBDotNet.SqlServer` enforces this:**

- Fails closed on startup/construction if any `ISqlServerReplicatedEntity` lacks a SQL Server `rowversion` concurrency token (`[Timestamp]` / `.IsRowVersion()`).
- Captures each entity's `RowVersion` atomically in `GetDocumentByIdAsync`, applies it as EF Core `OriginalValue` on update/soft-delete, executes pushes inside a retrying execution strategy + `ReadCommitted` SQL Server transaction, and translates both `DbUpdateConcurrencyException` and SQL Server duplicate-create errors (`2627`/`2601` on `ReplicatedDocumentId`) into `DocumentConcurrencyException`.

**Required mitigation for custom non-SQL-Server providers:** Protect writes in your `IDocumentService<TDocument>` using optimistic concurrency tokens or row-locked/serializable transactions inside `ExecutePushAsync`, throwing `DocumentConcurrencyException` (carrying conflicting document IDs) after rollback instead of performing blind last-write overwrites.

### 2. Monotonic Commit-Order `UpdatedAt` Visibility (`FindingCommitOrder.cfg`)

Under MVCC / snapshot isolation databases (such as SQL Server Read Committed Snapshot Isolation or PostgreSQL), `MutationResolver<TDocument>` assigns `UpdatedAt = DateTimeOffset.UtcNow` *before* `SaveChangesAsync`. If Transaction B receives a slightly later `UpdatedAt` and commits before Transaction A, a concurrent pull query can observe Transaction B, advance its checkpoint to B's `UpdatedAt`, and permanently skip Transaction A once A commits.

**How `RxDBDotNet.SqlServer` enforces this:**

- Filters `GetQueryableDocuments()` pulls natively with `[RowVersion] < MIN_ACTIVE_ROWVERSION()` (`FilterVisibleToPull`) so RCSI pulls never observe rows written after the oldest uncommitted write transaction.
- Stamps `UpdatedAt` atomically on SQL Server using `SYSDATETIMEOFFSET()` inside the active write transaction and refreshes in-memory entities before emitting post-commit subscription events.

**Required mitigation for custom non-SQL-Server providers requiring strict zero-skip replication under concurrent writes:**

- Override `UpdatedAt` at commit visibility order (for example via a database commit-order mechanism or transaction-visibility watermark equivalent to SQL Server's `MIN_ACTIVE_ROWVERSION()`), **or**
- Serialize commits per replicated collection/partition, **or**
- Apply a commit-lag watermark on `GetQueryableDocuments()` so pulls only observe transactions older than the maximum active write duration.

### 3. Row-Level and Tenant Isolation

`DocumentSecurityOptions<TDocument>` authorizes document-*type* operations (`Read`, `Create`, `Update`, `Delete`). Multi-tenant applications must additionally enforce row-level ownership inside:

- `IDocumentService<TDocument>.GetQueryableDocuments()` (scope queries to the caller's tenant/permissions).
- `IDocumentService<TDocument>.GetDocumentByIdAsync()` and write methods (verify target document ownership before returning or modifying). On SQL Server (`RxDBDotNet.SqlServer`), overriding `SqlServerDocumentService.GetBaseEntityQuery()` applies this predicate consistently across pulls, point-in-time lookups, database-side timestamp stamping, and duplicate-create conflict checks.
- A custom `SubscriptionResolver<TDocument>` registered via `AddReplicatedDocument<TDocument, TSubscriptionResolver>()` (filter live events per subscriber claims).

### 4. Post-Commit Event Publishing

Publish events through `IEventPublisher.PublishDocumentChangedEventAsync` only **after** the write transaction (`SaveChangesAsync` or `ExecutePushAsync`) has durably committed—never inside `CreateDocumentAsync` / `UpdateDocumentAsync` / `MarkAsDeletedAsync` or before an outer push transaction commits (`RxDBDotNet.SqlServer` handles this automatically).

## Reporting Security Vulnerabilities

Please report suspected vulnerabilities privately rather than opening a public issue. See [SECURITY.md](../SECURITY.md).
