# Getting Started with RxDBDotNet

This guide walks through integrating **RxDBDotNet** into an ASP.NET Core + Hot Chocolate `13.x` GraphQL backend and connecting it to an RxDB client.

## Prerequisites

- **.NET 8.0 SDK** (`net8.0`)
- **Hot Chocolate `13.x`** (core packages `HotChocolate.AspNetCore`, `HotChocolate.Data`, `HotChocolate.Types`, and in-memory subscriptions are installed transitively via `RxDBDotNet`; install `HotChocolate.AspNetCore.Authorization` `13.x` when calling `.AddAuthorization()` on `IRequestExecutorBuilder`)
- **Event broker for subscriptions**: `AddInMemorySubscriptions()` (included transitively) for single-instance development or `AddRedisSubscriptions(...)` (requires `HotChocolate.Subscriptions.Redis` `13.x`) for multi-instance production deployments
- **Optional (for the example app)**: Docker Compose and Node.js `22.x`

## 1. Install the NuGet Package

```bash
dotnet add package RxDBDotNet
```

`v2.0.0` natively supports and is tested against **SQL Server** via the companion `RxDBDotNet.SqlServer` package (recommended for all SQL Server backends; core `RxDBDotNet` stays database-agnostic so contributors can build additional database provider packages):

```bash
dotnet add package RxDBDotNet.SqlServer
```

If you enable GraphQL policy enforcement (`.AddAuthorization()`) or multi-instance Redis subscriptions (`.AddRedisSubscriptions(...)`), also install the matching Hot Chocolate `13.x` packages (matching the `HotChocolate` version referenced by your `RxDBDotNet` package, e.g., `13.9.21`):

```bash
dotnet add package HotChocolate.AspNetCore.Authorization --version 13.9.21
dotnet add package HotChocolate.Subscriptions.Redis --version 13.9.21
```

## 2. Define a Replicated Document

Every replicated model implements `RxDBDotNet.Documents.IReplicatedDocument`. Apply Hot Chocolate's `[GraphQLName("...")]` attribute if you want the exposed GraphQL type name to differ from the C# class name (for example mapping `ReplicatedWorkspace` to `Workspace`).

```csharp
using HotChocolate;
using RxDBDotNet.Documents;

[GraphQLName("Workspace")]
public sealed class ReplicatedWorkspace : IReplicatedDocument
{
    public required Guid Id { get; init; }
    public required string Name { get; set; }
    public required DateTimeOffset UpdatedAt { get; set; }
    public required bool IsDeleted { get; set; }
    public List<string>? Topics { get; set; }
}
```

Key contract details:

- **`Id`**: Client-generated `Guid` supporting offline document creation.
- **`UpdatedAt`**: Must have a setter so `MutationResolver<TDocument>` can overwrite client-supplied timestamps with authoritative server timestamps on every push.
- **`IsDeleted`**: RxDB uses soft-delete tombstones (`true`) rather than physical deletes so offline clients observe deletions during pull/stream sync.
- **`Topics`**: Optional list of topic strings enabling subscription-side filtering.

## 3. Implement `IDocumentService<TDocument>`

### Option A: First-Class SQL Server Provider (`RxDBDotNet.SqlServer`, Recommended for SQL Server)

`v2.0.0` provides first-class, integration-tested SQL Server support through `RxDBDotNet.SqlServer`:

1. Implement `ISqlServerReplicatedEntity` on your EF Core entity with a `[Timestamp]` / `.IsRowVersion()` `byte[] RowVersion` concurrency token.
2. Call `modelBuilder.ConfigureSqlServerReplication()` in `DbContext.OnModelCreating`, enable `READ_COMMITTED_SNAPSHOT ON` (`await dbContext.Database.EnableReadCommittedSnapshotAsync()`), and validate startup configuration fail-closed (`dbContext.ValidateSqlServerReplicationModel()`).
3. Inherit `SqlServerDocumentService<TDbContext, TEntity, TDocument>` and implement `ProjectToDocuments`, `MapToDocument`, `Update`, and `CreateAsync` (plus optional `GetBaseEntityQuery` for tenant predicates and `IncludeEntityNavigations` for `.Include(...)`).

`SqlServerDocumentService` automatically handles:

- **Fail-closed startup validation** verifying every replicated entity configures a SQL Server `rowversion` concurrency token and replication database functions.
- **RowVersion OCC & duplicate-create conflict translation**: captures `RowVersion` during `GetDocumentByIdAsync`, applies it as EF Core `OriginalValue` before updates/soft-deletes, runs pushes inside a retrying execution strategy + `ReadCommitted` transaction via `ExecutePushAsync`, and translates both `DbUpdateConcurrencyException` and SQL Server `2627`/`2601` duplicate-create races into `DocumentConcurrencyException` so `MutationResolver<TDocument>` returns clean RxDB conflict rows.
- **RCSI `MIN_ACTIVE_ROWVERSION()` pull visibility & DB-side `SYSDATETIMEOFFSET()` timestamps**: filters pull queries natively with `[RowVersion] < MIN_ACTIVE_ROWVERSION()` and stamps `UpdatedAt` atomically inside the SQL Server transaction before publishing post-commit subscription events.

See [src/RxDBDotNet.SqlServer/README.md](../src/RxDBDotNet.SqlServer/README.md) and [example/LiveDocs.GraphQLApi](../example/LiveDocs.GraphQLApi) for the complete SQL Server setup.

### Option B: Custom `IDocumentService<TDocument>` (Other Databases)

Core `RxDBDotNet` remains database-agnostic so you can implement `RxDBDotNet.Services.IDocumentService<TDocument>` for any data store:

| Method | Responsibility |
| :--- | :--- |
| `GetQueryableDocuments()` | Return an untracked `IQueryable<TDocument>` (for example `.AsNoTracking()`) without pre-applied sorting or `Take(...)`. RxDBDotNet applies checkpoint predicates, GraphQL filters, ordering, and limits. |
| `ExecuteQueryAsync(query, ct)` | Materialize the refined query (for example `query.ToListAsync(ct)`). |
| `GetDocumentByIdAsync(id, ct)` | Return the current persisted document for `id`, or `null` if it does not exist. |
| `CreateDocumentAsync(doc, ct)` | Stage a new document for persistence. |
| `UpdateDocumentAsync(doc, ct)` | Stage updates to an existing document. |
| `MarkAsDeletedAsync(doc, ct)` | Stage a soft delete (`IsDeleted = true`). Do not physically delete the row. |
| `AreDocumentsEqual(a, b)` | Perform deep content equality used to compare the server's current document against `AssumedMasterState` for conflict detection. |
| `SaveChangesAsync(ct)` | Atomically commit all staged mutations in a single transaction, then publish change events via `IEventPublisher`. |
| `ExecutePushAsync(pushAction, ct)` | *(Default interface method)* Optionally wrap push categorization and persistence in a transaction / execution strategy, throwing `DocumentConcurrencyException` after rollback so `MutationResolver<TDocument>` re-reads committed server state as clean RxDB conflicts. |

> **Production persistence contracts:** Before deploying a custom provider to production under concurrent writers, review the optimistic concurrency control (OCC) and commit-order visibility/timestamp contracts in [Security Model](security-model.md#host-persistence-contracts).

### Publishing Live Subscription Events

Inject `IEventPublisher` into your document service, queue changed documents during `CreateDocumentAsync` / `UpdateDocumentAsync` / `MarkAsDeletedAsync`, and publish them **after** the write transaction commits (`SaveChangesAsync`, or after `ExecutePushAsync` commits when overriding `ExecutePushAsync`):

```csharp
public async Task SaveChangesAsync(CancellationToken cancellationToken)
{
    await _dbContext.SaveChangesAsync(cancellationToken);

    foreach (var changedDocument in _pendingEvents)
    {
        await _eventPublisher.PublishDocumentChangedEventAsync(changedDocument, cancellationToken);
    }

    _pendingEvents.Clear();
}
```

Publishing after commit guarantees subscribers never receive phantom events for rolled-back transactions.

## 4. Configure DI and the GraphQL Server

Register your document service and wire Hot Chocolate in `Program.cs`:

```csharp
using RxDBDotNet.Extensions;
using RxDBDotNet.Security;
using RxDBDotNet.Services;

builder.Services.AddScoped<IDocumentService<ReplicatedWorkspace>, WorkspaceService>();

builder.Services
    .AddGraphQLServer()
    .AddAuthorization()
    // Required: RxDBDotNet push mutations rely on Hot Chocolate mutation conventions
    .AddMutationConventions()
    // Registers IEventPublisher, filtering, WebSocket JWT auth interceptor, and root types
    .AddReplication()
    .AddReplicatedDocument<ReplicatedWorkspace>(options =>
    {
        options.Security
            .RequirePolicyToRead("CanReadWorkspace")
            .RequirePolicy(Operation.Create | Operation.Update | Operation.Delete, "IsWorkspaceAdmin");
    })
    .AddInMemorySubscriptions();

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();
app.UseWebSockets();
app.MapGraphQL();

app.Run();
```

Notes on registration:

- **Explicit `AddMutationConventions()`**: RxDBDotNet intentionally does not call `AddMutationConventions()` on your behalf so your application controls global mutation convention settings.
- **Existing root types**: If your schema already defines custom `Query`, `Mutation`, or `Subscription` root types, `AddReplication()` preserves them and attaches replication fields as type extensions.
- **Custom subscription resolvers**: Use `.AddReplicatedDocument<TDocument, TSubscriptionResolver>(...)` when streams need per-connection claims checks, tenant isolation, or custom projection. See [Authentication and Subscriptions](authentication-and-subscriptions.md).

## 5. Registering Custom Push Error Types

Push mutations automatically map `AuthenticationException` (`AuthenticationError`) and `UnauthorizedAccessException` (`UnauthorizedAccessError`). Register additional domain exceptions via `options.Errors`:

```csharp
builder.Services
    .AddGraphQLServer()
    .AddMutationConventions()
    .AddReplication()
    .AddReplicatedDocument<ReplicatedUser>(options =>
    {
        options.Errors.Add(typeof(UserNameTakenException));
        options.Errors.Add(typeof(InvalidUserNameException));
    });
```

Whenever any mapped error occurs, `PushPayloadNonNullDataTypeInterceptor` ensures the payload's document field returns an empty array `[]` alongside the `errors` array so RxDB clients always receive a valid array.

## 6. Generated GraphQL Schema

For a document whose GraphQL name is `Workspace`, RxDBDotNet generates:

- **Query**: `pullWorkspace(checkpoint: WorkspaceInputCheckpoint, limit: Int!, where: WorkspaceFilterInput): WorkspacePullBulk!`
- **Mutation**: `pushWorkspace(input: PushWorkspaceInput!): PushWorkspacePayload!`
  - Input field: `workspacePushRow: [WorkspaceInputPushRow]`
  - Payload fields: `workspace: [Workspace!]` (always serialized as a non-null array at runtime) and `errors: [PushWorkspaceError!]`
- **Subscription**: `streamWorkspace(headers: WorkspaceInputHeaders, topics: [String!]): WorkspacePullBulk!`
- **Checkpoint types**: output `Checkpoint` (`lastDocumentId: UUID`, `updatedAt: ReplicationCheckpointDateTime`) and input `WorkspaceInputCheckpoint` (`lastDocumentId: ID`, `updatedAt: ReplicationCheckpointDateTime`)

## 7. Running the Example Full-Stack App

Run the included SQL Server, Redis, and .NET GraphQL API from the repository root:

```bash
docker compose -f example/docker-compose.yml up -d
dotnet run --project example/LiveDocs.GraphQLApi
```

Then follow [example/livedocs-client/README.md](../example/livedocs-client/README.md#running-the-example) to install client dependencies, configure `.env.local`, and start the Next.js RxDB frontend.

- Frontend: `http://localhost:3000`
- GraphQL endpoint & Banana Cake Pop IDE: `http://localhost:5414/graphql`
- Health check: `http://localhost:5414/health`

## Next Steps

- Configure JWT/OIDC WebSocket authentication and custom subscription resolvers in [Authentication and Subscriptions](authentication-and-subscriptions.md).
- Review policy semantics and persistence contracts in [Security Model](security-model.md).
- Configure RxDB client checkpoints safely in [Checkpoint Precision](checkpoint-precision.md).
- Explore full TypeScript RxDB client builders in [example/livedocs-client/README.md](../example/livedocs-client/README.md).
