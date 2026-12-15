// src/RxDBDotNet.SqlServer/SqlServerDocumentService.cs

using System;
using System.Collections.Generic;
using System.Data;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage;
using RxDBDotNet.Diagnostics;
using RxDBDotNet.Documents;
using RxDBDotNet.Services;

namespace RxDBDotNet.SqlServer;

/// <summary>
/// First-class SQL Server implementation of <see cref="IDocumentService{TDocument}"/> providing:
/// <list type="bullet">
/// <item><description>Fail-closed <c>rowversion</c> concurrency token validation on construction.</description></item>
/// <item><description>Pull visibility filtered by <c>[RowVersion] &lt; MIN_ACTIVE_ROWVERSION()</c> for safe RCSI pagination.</description></item>
/// <item><description>Optimistic concurrency control capturing <c>RowVersion</c> during categorization and applying it as <c>OriginalValue</c> on update/soft-delete.</description></item>
/// <item><description>Execution-strategy-compatible transactional push execution translating <see cref="DbUpdateConcurrencyException"/> and duplicate-create races (SQL Server errors 2627/2601 on <see cref="ISqlServerReplicatedEntity.ReplicatedDocumentId"/>) into <see cref="DocumentConcurrencyException"/>.</description></item>
/// <item><description>Database-side <c>SYSDATETIMEOFFSET()</c> timestamps stamped inside the transaction and post-commit event publishing.</description></item>
/// </list>
/// </summary>
/// <typeparam name="TDbContext">The Entity Framework Core <see cref="DbContext"/> type.</typeparam>
/// <typeparam name="TEntity">The SQL Server replicated entity type implementing <see cref="ISqlServerReplicatedEntity"/>.</typeparam>
/// <typeparam name="TDocument">The RxDB replicated document type implementing <see cref="IReplicatedDocument"/>.</typeparam>
public abstract class SqlServerDocumentService<TDbContext, TEntity, TDocument> : IDocumentService<TDocument>
    where TDbContext : DbContext
    where TEntity : class, ISqlServerReplicatedEntity
    where TDocument : class, IReplicatedDocument
{
    private const int SqlServerPrimaryOrUniqueKeyViolation = 2627;
    private const int SqlServerUniqueIndexViolation = 2601;

    private readonly Dictionary<Guid, byte[]> _capturedRowVersions = [];
    private readonly List<TEntity> _touchedEntities = [];
    private readonly HashSet<Guid> _touchedEntityIds = [];
    private readonly HashSet<Guid> _addedDocumentIds = [];
    private readonly Dictionary<Guid, StampedEntityMetadata> _stampedMetadata = [];
    private bool _inPushScope;

    /// <summary>
    /// Initializes a new instance of the <see cref="SqlServerDocumentService{TDbContext, TEntity, TDocument}"/> class
    /// and validates that <typeparamref name="TEntity"/> configures a SQL Server <c>rowversion</c> concurrency token.
    /// </summary>
    /// <param name="dbContext">The EF Core <see cref="DbContext"/>.</param>
    /// <param name="eventPublisher">The event publisher invoked after changes commit.</param>
    /// <exception cref="ArgumentNullException">Thrown when <paramref name="dbContext"/> or <paramref name="eventPublisher"/> is <see langword="null"/>.</exception>
    /// <exception cref="InvalidOperationException">Thrown when <typeparamref name="TEntity"/> lacks a configured SQL Server <c>rowversion</c> concurrency token or required SQL Server replication functions.</exception>
    protected SqlServerDocumentService(TDbContext dbContext, IEventPublisher eventPublisher)
    {
        ArgumentNullException.ThrowIfNull(dbContext);
        ArgumentNullException.ThrowIfNull(eventPublisher);

        DbContext = dbContext;
        EventPublisher = eventPublisher;

        DbContext.Model.ValidateSqlServerReplicatedEntity<TEntity>();
    }

    /// <summary>
    /// Gets the underlying EF Core <see cref="DbContext"/>.
    /// </summary>
    protected TDbContext DbContext { get; }

    /// <summary>
    /// Gets the event publisher used to emit post-commit document change notifications.
    /// </summary>
    protected IEventPublisher EventPublisher { get; }

    /// <inheritdoc />
    public virtual IQueryable<TDocument> GetQueryableDocuments()
    {
        return ProjectToDocuments(GetBaseEntityQuery().AsNoTracking().FilterVisibleToPull());
    }

    /// <inheritdoc />
    public virtual Task<List<TDocument>> ExecuteQueryAsync(
        IQueryable<TDocument> query,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(query);
        return query.ToListAsync(cancellationToken);
    }

    /// <inheritdoc />
    public virtual async Task<TDocument?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken)
    {
        var entity = await IncludeEntityNavigations(GetBaseEntityQuery())
            .AsNoTracking()
            .SingleOrDefaultAsync(
                e => EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId)) == id,
                cancellationToken)
            .ConfigureAwait(false);

        if (entity is null)
        {
            _capturedRowVersions.Remove(id);
            return null;
        }

        CaptureRowVersion(id, entity.RowVersion);
        return MapToDocument(entity);
    }

    /// <inheritdoc />
    public virtual async Task<TDocument> CreateDocumentAsync(TDocument document, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(document);

        var newEntity = await CreateAsync(document, cancellationToken).ConfigureAwait(false);
        await DbContext.Set<TEntity>().AddAsync(newEntity, cancellationToken).ConfigureAwait(false);

        _addedDocumentIds.Add(newEntity.ReplicatedDocumentId);
        TrackTouchedEntity(newEntity);

        return document;
    }

    /// <inheritdoc />
    public virtual async Task<TDocument> UpdateDocumentAsync(TDocument document, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(document);

        var existingEntity = await FindEntityByDocumentIdAsync(document.Id, cancellationToken)
            .ConfigureAwait(false);

        if (existingEntity is null)
        {
            throw new DocumentConcurrencyException(
                $"Document '{document.Id}' no longer exists in SQL Server.",
                [document.Id]);
        }

        existingEntity = Update(document, existingEntity);
        existingEntity.UpdatedAt = document.UpdatedAt;
        ApplyCapturedRowVersion(existingEntity, document.Id);
        TrackTouchedEntity(existingEntity);

        return document;
    }

    /// <inheritdoc />
    public virtual async Task<TDocument> MarkAsDeletedAsync(TDocument document, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(document);

        var existingEntity = await FindEntityByDocumentIdAsync(document.Id, cancellationToken)
            .ConfigureAwait(false);

        if (existingEntity is null)
        {
            throw new DocumentConcurrencyException(
                $"Document '{document.Id}' no longer exists in SQL Server.",
                [document.Id]);
        }

        existingEntity.IsDeleted = true;
        existingEntity.UpdatedAt = document.UpdatedAt;
        ApplyCapturedRowVersion(existingEntity, document.Id);
        TrackTouchedEntity(existingEntity);

        return document;
    }

    /// <inheritdoc />
    public virtual bool AreDocumentsEqual(TDocument document1, TDocument document2)
    {
        ArgumentNullException.ThrowIfNull(document1);
        ArgumentNullException.ThrowIfNull(document2);

        return document1.Equals(document2);
    }

    /// <inheritdoc />
    /// <remarks>
    /// Inside <see cref="ExecutePushAsync"/>, persists changes and stamps database-side <c>SYSDATETIMEOFFSET()</c>
    /// within the active push transaction while deferring event publication until commit. When called standalone,
    /// executes within an execution-strategy-compatible <see cref="IsolationLevel.ReadCommitted"/> transaction and
    /// publishes events after commit.
    /// </remarks>
    /// <exception cref="InvalidOperationException">
    /// Thrown when called outside <see cref="ExecutePushAsync"/> while an ambient EF Core database transaction is active.
    /// </exception>
    public virtual async Task SaveChangesAsync(CancellationToken cancellationToken)
    {
        if (_inPushScope)
        {
            await SaveAndStampInActiveTransactionAsync(cancellationToken).ConfigureAwait(false);
            return;
        }

        if (DbContext.Database.CurrentTransaction is not null)
        {
            throw new InvalidOperationException(
                "SqlServerDocumentService.SaveChangesAsync cannot execute inside an ambient database transaction. "
                + "Commit or roll back the active transaction before saving replicated documents.");
        }

        var executionStrategy = DbContext.Database.CreateExecutionStrategy();
        try
        {
            await executionStrategy.ExecuteAsync(
                    ct => SaveStandaloneInTransactionAsync(ct),
                    cancellationToken)
                .ConfigureAwait(false);
        }
        catch
        {
            DbContext.ChangeTracker.Clear();
            ResetPushState();
            throw;
        }

        List<TDocument> eventsToPublish;
        try
        {
            eventsToPublish = CompleteCommittedChanges();
        }
        finally
        {
            ResetPushState();
        }

        await PublishEventsAsync(eventsToPublish, cancellationToken).ConfigureAwait(false);
    }

    /// <inheritdoc />
    /// <remarks>
    /// Runs <paramref name="pushAction"/> inside an execution-strategy-compatible
    /// <see cref="IsolationLevel.ReadCommitted"/> SQL Server transaction, translates concurrency and
    /// duplicate-create races into <see cref="DocumentConcurrencyException"/> after rollback, and publishes
    /// change events only after commit.
    /// </remarks>
    /// <exception cref="InvalidOperationException">
    /// Thrown when invoked inside an active ambient EF Core database transaction or nested push scope.
    /// </exception>
    public virtual async Task<List<TDocument>> ExecutePushAsync(
        Func<CancellationToken, Task<List<TDocument>>> pushAction,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(pushAction);

        if (_inPushScope || DbContext.Database.CurrentTransaction is not null)
        {
            throw new InvalidOperationException(
                "SqlServerDocumentService.ExecutePushAsync cannot execute inside an ambient database transaction. "
                + "Commit or roll back the active transaction before executing a replicated push.");
        }

        var executionStrategy = DbContext.Database.CreateExecutionStrategy();
        var (conflicts, eventsToPublish) = await executionStrategy.ExecuteAsync(
                ct => ExecutePushInOwnedTransactionAsync(pushAction, ct),
                cancellationToken)
            .ConfigureAwait(false);

        await PublishEventsAsync(eventsToPublish, cancellationToken).ConfigureAwait(false);
        return conflicts;
    }

    /// <summary>
    /// Returns the base <see cref="IQueryable{TEntity}"/> for pull queries, point-in-time lookups,
    /// database-side timestamp stamping, and duplicate-create conflict checks.
    /// Override to apply tenant isolation or global entity-level predicates; entities created or updated
    /// through this service must remain visible through this query.
    /// </summary>
    /// <returns>The base entity query before <c>AsNoTracking()</c> or <c>MIN_ACTIVE_ROWVERSION()</c> filtering.</returns>
    protected virtual IQueryable<TEntity> GetBaseEntityQuery()
    {
        return DbContext.Set<TEntity>();
    }

    /// <summary>
    /// Applies navigation <c>.Include(...)</c> clauses needed to materialize <typeparamref name="TEntity"/>
    /// for <see cref="MapToDocument"/> and <see cref="Update"/>.
    /// </summary>
    /// <param name="query">The entity query to augment.</param>
    /// <returns>The query with required navigations included.</returns>
    protected virtual IQueryable<TEntity> IncludeEntityNavigations(IQueryable<TEntity> query)
    {
        return query;
    }

    /// <summary>
    /// Finds a tracked entity by its <see cref="ISqlServerReplicatedEntity.ReplicatedDocumentId"/>.
    /// </summary>
    /// <param name="documentId">The replicated document identifier.</param>
    /// <param name="cancellationToken">A token to cancel the operation.</param>
    /// <returns>The tracked entity, or <see langword="null"/> if no matching entity exists.</returns>
    protected virtual Task<TEntity?> FindEntityByDocumentIdAsync(Guid documentId, CancellationToken cancellationToken)
    {
        return IncludeEntityNavigations(GetBaseEntityQuery())
            .SingleOrDefaultAsync(
                e => EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId)) == documentId,
                cancellationToken);
    }

    /// <summary>
    /// Captures the <c>rowversion</c> read during categorization so subsequent update or soft-delete
    /// operations enforce optimistic concurrency against the exact version observed during conflict checking.
    /// </summary>
    /// <param name="documentId">The replicated document identifier.</param>
    /// <param name="rowVersion">The SQL Server <c>rowversion</c> value read with the document.</param>
    protected void CaptureRowVersion(Guid documentId, byte[] rowVersion)
    {
        ArgumentNullException.ThrowIfNull(rowVersion);

        var copy = rowVersion.ToArray();
        if (_inPushScope)
        {
            _capturedRowVersions.TryAdd(documentId, copy);
        }
        else
        {
            _capturedRowVersions[documentId] = copy;
        }
    }

    /// <summary>
    /// Projects an entity query into replicated documents.
    /// Called by <see cref="GetQueryableDocuments"/> after applying <c>AsNoTracking()</c> and
    /// <see cref="SqlServerReplicationFunctions.FilterVisibleToPull{TEntity}"/>.
    /// </summary>
    /// <param name="query">The visibility-filtered entity query.</param>
    /// <returns>The projected <see cref="IQueryable{TDocument}"/>.</returns>
    protected abstract IQueryable<TDocument> ProjectToDocuments(IQueryable<TEntity> query);

    /// <summary>
    /// Maps a materialized entity to its corresponding replicated document.
    /// </summary>
    /// <param name="entityToMap">The entity to map.</param>
    /// <returns>The mapped replicated document.</returns>
    protected abstract TDocument MapToDocument(TEntity entityToMap);

    /// <summary>
    /// Applies document changes onto an existing tracked entity.
    /// </summary>
    /// <param name="updatedDocument">The incoming document state.</param>
    /// <param name="entityToUpdate">The tracked entity to update.</param>
    /// <returns>The updated entity.</returns>
    protected abstract TEntity Update(TDocument updatedDocument, TEntity entityToUpdate);

    /// <summary>
    /// Creates a new storage entity from an incoming replicated document.
    /// </summary>
    /// <param name="newDocument">The incoming document state.</param>
    /// <param name="cancellationToken">A token to cancel the operation.</param>
    /// <returns>A task containing the newly constructed entity.</returns>
    protected abstract Task<TEntity> CreateAsync(TDocument newDocument, CancellationToken cancellationToken);

    private async Task<(List<TDocument> Conflicts, List<TDocument> EventsToPublish)> ExecutePushInOwnedTransactionAsync(
        Func<CancellationToken, Task<List<TDocument>>> pushAction,
        CancellationToken cancellationToken)
    {
        ResetPushState();
        DbContext.ChangeTracker.Clear();

        var committed = false;

        try
        {
            var conflicts = await ExecuteInTransactionAsync(
                    async (transaction, ct) =>
                    {
                        _inPushScope = true;
                        var pushConflicts = await pushAction(ct).ConfigureAwait(false);

                        if (pushConflicts.Count == 0 && _touchedEntities.Count > 0)
                        {
                            await transaction.CommitAsync(ct).ConfigureAwait(false);
                            committed = true;
                        }
                        else
                        {
                            await transaction.RollbackAsync(ct).ConfigureAwait(false);
                        }

                        return pushConflicts;
                    },
                    cancellationToken)
                .ConfigureAwait(false);

            if (!committed)
            {
                return (conflicts, []);
            }

            var eventsToPublish = CompleteCommittedChanges();
            if (SqlServerReplicationDiagnostics.IsEnabled(SqlServerReplicationDiagnostics.PushCommitted))
            {
                SqlServerReplicationDiagnostics.Write(
                    SqlServerReplicationDiagnostics.PushCommitted,
                    new SqlServerPushCommittedEvent(
                        typeof(TDocument).Name,
                        ReplicationDiagnostics.CurrentPushId,
                        SqlServerReplicationDiagnostics.CreateCommittedSnapshots(
                            eventsToPublish,
                            id => _stampedMetadata[id].RowVersion)));
            }

            return (conflicts, eventsToPublish);
        }
        finally
        {
            _inPushScope = false;
            if (!committed)
            {
                DbContext.ChangeTracker.Clear();
            }
            ResetPushState();
        }
    }

    private Task<bool> SaveStandaloneInTransactionAsync(CancellationToken cancellationToken)
    {
        _stampedMetadata.Clear();

        return ExecuteInTransactionAsync(
            async (transaction, ct) =>
            {
                await SaveAndStampInActiveTransactionAsync(ct).ConfigureAwait(false);
                await transaction.CommitAsync(ct).ConfigureAwait(false);
                return true;
            },
            cancellationToken);
    }

    private async Task<TResult> ExecuteInTransactionAsync<TResult>(
        Func<IDbContextTransaction, CancellationToken, Task<TResult>> action,
        CancellationToken cancellationToken)
    {
        var transaction = await DbContext.Database
            .BeginTransactionAsync(IsolationLevel.ReadCommitted, cancellationToken)
            .ConfigureAwait(false);

        TResult result;
        await using (transaction.ConfigureAwait(false))
        {
            try
            {
                result = await action(transaction, cancellationToken).ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                await HandleTransactionFailureAsync(ex, transaction, cancellationToken).ConfigureAwait(false);
                throw;
            }
        }

        return result;
    }

    private async Task HandleTransactionFailureAsync(
        Exception exception,
        IDbContextTransaction transaction,
        CancellationToken cancellationToken)
    {
        if (exception is DbUpdateConcurrencyException concurrencyException)
        {
            throw await HandleConcurrencyExceptionAsync(concurrencyException, transaction).ConfigureAwait(false);
        }

        if (exception is DbUpdateException dbUpdateException && IsSqlServerDuplicateKeyException(dbUpdateException))
        {
            await HandleDuplicateKeyConflictAsync(dbUpdateException, transaction, cancellationToken)
                .ConfigureAwait(false);
            return;
        }

        await SafeRollbackAsync(transaction).ConfigureAwait(false);

        if (exception is DocumentConcurrencyException documentConcurrencyException)
        {
            EmitPushRolledBack(
                documentConcurrencyException.ConflictingDocumentIds,
                documentConcurrencyException.GetType().Name);
        }
    }

    private async Task<DocumentConcurrencyException> HandleConcurrencyExceptionAsync(
        DbUpdateConcurrencyException exception,
        IDbContextTransaction transaction)
    {
        var conflictingIds = ExtractConflictingDocumentIds(exception);
        await SafeRollbackAsync(transaction).ConfigureAwait(false);
        return CreateConcurrencyException(
            "A concurrent modification was detected while saving replicated documents.",
            conflictingIds,
            exception);
    }

    private List<TDocument> CompleteCommittedChanges()
    {
        DbContext.ChangeTracker.AcceptAllChanges();
        return ApplyStampedMetadataAndCollectEvents();
    }

    private async Task SaveAndStampInActiveTransactionAsync(CancellationToken cancellationToken)
    {
        await DbContext.SaveChangesAsync(acceptAllChangesOnSuccess: false, cancellationToken).ConfigureAwait(false);

        if (_touchedEntities.Count == 0)
        {
            return;
        }

        await StampDatabaseTimestampsAsync(cancellationToken).ConfigureAwait(false);
    }

    private async Task StampDatabaseTimestampsAsync(CancellationToken cancellationToken)
    {
        _stampedMetadata.Clear();

        if (_touchedEntities.Count == 1)
        {
            await StampSingleEntityTimestampAsync(_touchedEntities[0].ReplicatedDocumentId, cancellationToken)
                .ConfigureAwait(false);
            return;
        }

        var touchedIds = _touchedEntities.ConvertAll(e => e.ReplicatedDocumentId);

        await GetBaseEntityQuery()
            .Where(e => touchedIds.Contains(EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId))))
            .ExecuteUpdateAsync(
                setters => setters.SetProperty(
                    e => EF.Property<DateTimeOffset>(e, nameof(ISqlServerReplicatedEntity.UpdatedAt)),
                    _ => SqlServerReplicationFunctions.SysDateTimeOffset()),
                cancellationToken)
            .ConfigureAwait(false);

        var stampedById = await GetBaseEntityQuery()
            .AsNoTracking()
            .Where(e => touchedIds.Contains(EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId))))
            .Select(e => new StampedEntityMetadata(
                EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId)),
                EF.Property<DateTimeOffset>(e, nameof(ISqlServerReplicatedEntity.UpdatedAt)),
                EF.Property<byte[]>(e, nameof(ISqlServerReplicatedEntity.RowVersion))))
            .ToDictionaryAsync(item => item.ReplicatedDocumentId, cancellationToken)
            .ConfigureAwait(false);

        foreach (var entity in _touchedEntities)
        {
            if (!stampedById.TryGetValue(entity.ReplicatedDocumentId, out var stamped))
            {
                throw new InvalidOperationException(
                    $"Touched replicated entity '{entity.ReplicatedDocumentId}' was not visible through GetBaseEntityQuery() after saving.");
            }

            _stampedMetadata[entity.ReplicatedDocumentId] = stamped;
        }
    }

    private async Task StampSingleEntityTimestampAsync(Guid singleId, CancellationToken cancellationToken)
    {
        await GetBaseEntityQuery()
            .Where(e => EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId)) == singleId)
            .ExecuteUpdateAsync(
                setters => setters.SetProperty(
                    e => EF.Property<DateTimeOffset>(e, nameof(ISqlServerReplicatedEntity.UpdatedAt)),
                    _ => SqlServerReplicationFunctions.SysDateTimeOffset()),
                cancellationToken)
            .ConfigureAwait(false);

        _stampedMetadata[singleId] = await GetBaseEntityQuery()
            .AsNoTracking()
            .Where(e => EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId)) == singleId)
            .Select(e => new StampedEntityMetadata(
                EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId)),
                EF.Property<DateTimeOffset>(e, nameof(ISqlServerReplicatedEntity.UpdatedAt)),
                EF.Property<byte[]>(e, nameof(ISqlServerReplicatedEntity.RowVersion))))
            .SingleAsync(cancellationToken)
            .ConfigureAwait(false);
    }

    private List<TDocument> ApplyStampedMetadataAndCollectEvents()
    {
        var events = new List<TDocument>(_touchedEntities.Count);

        foreach (var entity in _touchedEntities)
        {
            ApplyStampedMetadata(entity, _stampedMetadata[entity.ReplicatedDocumentId]);
            events.Add(MapToDocument(entity));
        }

        return events;
    }

    private void ApplyStampedMetadata(TEntity entity, StampedEntityMetadata stamped)
    {
        entity.UpdatedAt = stamped.UpdatedAt;
        entity.RowVersion = stamped.RowVersion;

        var entry = DbContext.Entry(entity);

        var updatedAtProperty = entry.Property(nameof(ISqlServerReplicatedEntity.UpdatedAt));
        updatedAtProperty.CurrentValue = stamped.UpdatedAt;
        updatedAtProperty.OriginalValue = stamped.UpdatedAt;
        updatedAtProperty.IsModified = false;

        var rowVersionProperty = entry.Property(nameof(ISqlServerReplicatedEntity.RowVersion));
        rowVersionProperty.CurrentValue = stamped.RowVersion;
        rowVersionProperty.OriginalValue = stamped.RowVersion;
        rowVersionProperty.IsModified = false;
    }

    private void ApplyCapturedRowVersion(TEntity existingEntity, Guid documentId)
    {
        var entry = DbContext.Entry(existingEntity);

        if (_capturedRowVersions.TryGetValue(documentId, out var capturedRowVersion))
        {
            entry.Property(nameof(ISqlServerReplicatedEntity.RowVersion)).OriginalValue = capturedRowVersion;
        }

        entry.Property(nameof(ISqlServerReplicatedEntity.UpdatedAt)).IsModified = true;
    }

    private void TrackTouchedEntity(TEntity entity)
    {
        if (_touchedEntityIds.Add(entity.ReplicatedDocumentId))
        {
            _touchedEntities.Add(entity);
        }
    }

    private async Task HandleDuplicateKeyConflictAsync(
        DbUpdateException exception,
        IDbContextTransaction transaction,
        CancellationToken cancellationToken)
    {
        var addedIds = _addedDocumentIds.ToList();

        await SafeRollbackAsync(transaction).ConfigureAwait(false);

        if (addedIds.Count == 0)
        {
            return;
        }

        var existingIds = await GetBaseEntityQuery()
            .AsNoTracking()
            .Where(e => addedIds.Contains(EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId))))
            .Select(e => EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId)))
            .ToListAsync(cancellationToken)
            .ConfigureAwait(false);

        if (existingIds.Count > 0)
        {
            throw CreateConcurrencyException(
                "A concurrent document creation conflict was detected.",
                existingIds,
                exception);
        }
    }

    private static DocumentConcurrencyException CreateConcurrencyException(
        string message,
        IReadOnlyList<Guid> conflictingIds,
        Exception innerException)
    {
        EmitPushRolledBack(conflictingIds, innerException.GetType().Name);
        return new DocumentConcurrencyException(message, conflictingIds, innerException);
    }

    private static void EmitPushRolledBack(IReadOnlyCollection<Guid> conflictingIds, string failureType)
    {
        if (SqlServerReplicationDiagnostics.IsEnabled(SqlServerReplicationDiagnostics.PushRolledBack))
        {
            SqlServerReplicationDiagnostics.Write(
                SqlServerReplicationDiagnostics.PushRolledBack,
                new SqlServerPushRolledBackEvent(
                    typeof(TDocument).Name,
                    ReplicationDiagnostics.CurrentPushId,
                    Array.AsReadOnly(conflictingIds.ToArray()),
                    failureType));
        }
    }

    private static List<Guid> ExtractConflictingDocumentIds(DbUpdateException exception)
    {
        var ids = new HashSet<Guid>();

        foreach (var entry in exception.Entries)
        {
            if (entry.Entity is ISqlServerReplicatedEntity replicatedEntity)
            {
                ids.Add(replicatedEntity.ReplicatedDocumentId);
            }
        }

        return [.. ids];
    }

    private static bool IsSqlServerDuplicateKeyException(DbUpdateException exception)
    {
        for (Exception? current = exception; current is not null; current = current.InnerException)
        {
            if (current is SqlException sqlException)
            {
                foreach (SqlError error in sqlException.Errors)
                {
                    if (error.Number is SqlServerPrimaryOrUniqueKeyViolation or SqlServerUniqueIndexViolation)
                    {
                        return true;
                    }
                }

                return false;
            }
        }

        return false;
    }

    private async Task SafeRollbackAsync(IDbContextTransaction transaction)
    {
        try
        {
            await transaction.RollbackAsync(CancellationToken.None).ConfigureAwait(false);
        }
        catch
        {
            // SQL Server may already have aborted/rolled back the transaction on error.
        }

        _stampedMetadata.Clear();
    }

    private void ResetPushState()
    {
        _capturedRowVersions.Clear();
        _touchedEntities.Clear();
        _touchedEntityIds.Clear();
        _addedDocumentIds.Clear();
        _stampedMetadata.Clear();
    }

    private async Task PublishEventsAsync(List<TDocument> eventsToPublish, CancellationToken cancellationToken)
    {
        foreach (var changedDocument in eventsToPublish)
        {
            await EventPublisher.PublishDocumentChangedEventAsync(changedDocument, cancellationToken)
                .ConfigureAwait(false);
        }
    }

    private sealed record StampedEntityMetadata(
        Guid ReplicatedDocumentId,
        DateTimeOffset UpdatedAt,
        byte[] RowVersion);
}
