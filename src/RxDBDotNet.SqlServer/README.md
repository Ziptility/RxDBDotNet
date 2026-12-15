# RxDBDotNet.SqlServer

First-class SQL Server persistence provider for [RxDBDotNet](https://github.com/Ziptility/RxDBDotNet).

## Features

- **RowVersion Optimistic Concurrency Control (OCC):** Captures each read entity's SQL Server `rowversion` during push categorization (`GetDocumentByIdAsync`), applies it as EF Core `OriginalValue` before saving updates or soft-deletes, runs pushes inside a SQL Server `ReadCommitted` transaction compatible with EF Core retrying execution strategies, and converts both `DbUpdateConcurrencyException` and SQL Server duplicate-create races (`2627` / `2601` on `ReplicatedDocumentId`; unrelated business unique-index violations continue to surface as `DbUpdateException`) into `DocumentConcurrencyException` so `MutationResolver` returns clean RxDB conflict rows instead of HTTP/GraphQL errors.
- **RCSI `MIN_ACTIVE_ROWVERSION()` Pull Visibility:** Translates pull visibility predicates natively to `[e].[RowVersion] < MIN_ACTIVE_ROWVERSION()` so concurrent pulls under `READ_COMMITTED_SNAPSHOT ON` never skip past an open uncommitted write transaction.
- **Database-Side `SYSDATETIMEOFFSET()` Timestamps:** Stamps `UpdatedAt` atomically on SQL Server inside the push transaction and refreshes in-memory entities before publishing post-commit subscription events.
- **Fail-Closed Startup Validation:** `ValidateSqlServerReplicationModel()` and `SqlServerDocumentService` fail closed immediately with `InvalidOperationException` if any `ISqlServerReplicatedEntity` lacks a configured SQL Server `rowversion` concurrency token or if SQL Server replication functions were not registered via `modelBuilder.ConfigureSqlServerReplication()` (or `modelBuilder.UseSqlServerReplicationFunctions()`).
- **Opt-In Runtime Diagnostics (`SqlServerReplicationDiagnostics`):** Zero-overhead-when-disabled `DiagnosticListener` (`"RxDBDotNet.SqlServer.Replication"`) emitting post-commit `SYSDATETIMEOFFSET()` timestamps + `rowversion` snapshots (`PushCommitted`, before subscription publication) and concurrency transaction rollbacks (`PushRolledBack`) for observability and [TLC trace validation](https://github.com/Ziptility/RxDBDotNet/blob/main/docs/formal-verification.md#tlc-trace-validation-against-live-runtime-runs).

## Quick Start

1. Implement `ISqlServerReplicatedEntity` on your EF Core entity with a SQL Server `rowversion` concurrency token:

```csharp
using System;
using System.ComponentModel.DataAnnotations;
using RxDBDotNet.SqlServer;

public abstract class ReplicatedEntity : ISqlServerReplicatedEntity
{
    public required Guid Id { get; init; }
    public required Guid ReplicatedDocumentId { get; init; }
    public required bool IsDeleted { get; set; }
    public required DateTimeOffset UpdatedAt { get; set; }

    [Timestamp]
    public byte[] RowVersion { get; set; } = [];
}
```

2. Call `modelBuilder.ConfigureSqlServerReplication()` in `DbContext.OnModelCreating` and enable `READ_COMMITTED_SNAPSHOT ON` on your SQL Server database:

```csharp
protected override void OnModelCreating(ModelBuilder modelBuilder)
{
    base.OnModelCreating(modelBuilder);
    // ... entity mappings ...
    modelBuilder.ConfigureSqlServerReplication();
}
```

```csharp
await dbContext.Database.EnableReadCommittedSnapshotAsync(cancellationToken);
dbContext.ValidateSqlServerReplicationModel();
```

3. Inherit `SqlServerDocumentService<TDbContext, TEntity, TDocument>` for each replicated document service:

```csharp
public sealed class WorkspaceService(MyDbContext dbContext, IEventPublisher eventPublisher)
    : SqlServerDocumentService<MyDbContext, Workspace, ReplicatedWorkspace>(dbContext, eventPublisher)
{
    protected override IQueryable<ReplicatedWorkspace> ProjectToDocuments(IQueryable<Workspace> query) =>
        query.Select(w => new ReplicatedWorkspace
        {
            Id = w.ReplicatedDocumentId,
            Name = w.Name,
            IsDeleted = w.IsDeleted,
            UpdatedAt = w.UpdatedAt,
        });

    protected override ReplicatedWorkspace MapToDocument(Workspace entityToMap) => ...;
    protected override Workspace Update(ReplicatedWorkspace updatedDocument, Workspace entityToUpdate) => ...;
    protected override Task<Workspace> CreateAsync(ReplicatedWorkspace newDocument, CancellationToken cancellationToken) => ...;
}
```

## Operational Notes

- **Owned transaction boundaries:** `ExecutePushAsync`, standalone `SaveChangesAsync`, and `EnableReadCommittedSnapshotAsync` manage their own SQL Server transaction or DDL boundaries and fail closed with `InvalidOperationException` if invoked inside an active ambient EF Core transaction.
- **Tenant isolation:** Override `GetBaseEntityQuery()` to scope pull queries, point-in-time lookups, database-side timestamp stamping, and duplicate-create conflict checks to a tenant or entity-level predicate (entities created or updated through the service must remain visible through `GetBaseEntityQuery()`).
