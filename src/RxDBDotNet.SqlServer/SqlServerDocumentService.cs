// src/RxDBDotNet.SqlServer/SqlServerDocumentService.cs

using System;
using System.Collections.Generic;
using System.Data;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata;
using Microsoft.EntityFrameworkCore.Storage;
using RxDBDotNet.Documents;
using RxDBDotNet.Services;

namespace RxDBDotNet.SqlServer;

/// <summary>
/// First-class SQL Server implementation of <see cref="IDocumentService{TDocument}"/> providing:
/// <list type="bullet">
/// <item><description>Fail-closed <c>rowversion</c> concurrency token validation on construction.</description></item>
/// <item><description>Pull visibility filtered by <c>[RowVersion] &lt; MIN_ACTIVE_ROWVERSION()</c> for safe RCSI pagination.</description></item>
/// <item><description>Optimistic concurrency control capturing <c>RowVersion</c> during categorization and applying it as <c>OriginalValue</c> on update/soft-delete.</description></item>
/// <item><description>Execution-strategy-compatible transactional push execution translating <see cref="DbUpdateConcurrencyException"/> and duplicate-key races (SQL Server errors 2627/2601) into <see cref="DocumentConcurrencyException"/>.</description></item>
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
    private readonly List<TDocument> _pendingEvents = [];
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
        DbContext = dbContext ?? throw new ArgumentNullException(nameof(dbContext));
        EventPublisher = eventPublisher ?? throw new ArgumentNullException(nameof(eventPublisher));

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

        ApplyCapturedRowVersion(existingEntity, document.Id);
        existingEntity = Update(document, existingEntity);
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

        ApplyCapturedRowVersion(existingEntity, document.Id);
        existingEntity.IsDeleted = true;
        existingEntity.UpdatedAt = document.UpdatedAt;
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
    public virtual async Task SaveChangesAsync(CancellationToken cancellationToken)
    {
        if (_inPushScope)
        {
            await SaveAndStampInActiveTransactionAsync(cancellationToken).ConfigureAwait(false);
            return;
        }

        if (DbContext.Database.CurrentTransaction is not null)
        {
            await SaveAndStampInActiveTransactionAsync(cancellationToken).ConfigureAwait(false);
            var ambientEvents = _pendingEvents.ToList();
            ResetPushState();
            await PublishEventsAsync(ambientEvents, cancellationToken).ConfigureAwait(false);
            return;
        }

        var executionStrategy = DbContext.Database.CreateExecutionStrategy();
        var eventsToPublish = await executionStrategy.ExecuteAsync(
                ct => SaveStandaloneInTransactionAsync(ct),
                cancellationToken)
            .ConfigureAwait(false);

        await PublishEventsAsync(eventsToPublish, cancellationToken).ConfigureAwait(false);
    }

    /// <inheritdoc />
    public virtual async Task<List<TDocument>> ExecutePushAsync(
        Func<CancellationToken, Task<List<TDocument>>> pushAction,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(pushAction);

        if (DbContext.Database.CurrentTransaction is not null)
        {
            return await ExecutePushInAmbientTransactionAsync(pushAction, cancellationToken)
                .ConfigureAwait(false);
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
    /// Returns the base <see cref="IQueryable{TEntity}"/> for both pull queries and point-in-time lookups.
    /// Override to apply tenant isolation or global entity-level predicates.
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

        if (rowVersion.Length == 0)
        {
            return;
        }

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

        var transaction = await DbContext.Database
            .BeginTransactionAsync(IsolationLevel.ReadCommitted, cancellationToken)
            .ConfigureAwait(false);

        await using (transaction.ConfigureAwait(false))
        {
            try
            {
                _inPushScope = true;
                var conflicts = await pushAction(cancellationToken).ConfigureAwait(false);

                if (conflicts.Count == 0 && _touchedEntities.Count > 0)
                {
                    await transaction.CommitAsync(cancellationToken).ConfigureAwait(false);
                    return (conflicts, _pendingEvents.ToList());
                }

                await transaction.RollbackAsync(cancellationToken).ConfigureAwait(false);
                return (conflicts, []);
            }
            catch (DbUpdateConcurrencyException ex)
            {
                var conflictingIds = ExtractConflictingDocumentIds(ex);
                await SafeRollbackAndResetAsync(transaction).ConfigureAwait(false);
                throw new DocumentConcurrencyException(
                    "A concurrent modification was detected while saving replicated documents.",
                    conflictingIds,
                    ex);
            }
            catch (DbUpdateException ex) when (IsSqlServerDuplicateKeyException(ex))
            {
                await HandleDuplicateKeyConflictAsync(ex, transaction, cancellationToken).ConfigureAwait(false);
                throw;
            }
            catch
            {
                await SafeRollbackAndResetAsync(transaction).ConfigureAwait(false);
                throw;
            }
            finally
            {
                _inPushScope = false;
                ResetPushState();
            }
        }
    }

    private async Task<List<TDocument>> ExecutePushInAmbientTransactionAsync(
        Func<CancellationToken, Task<List<TDocument>>> pushAction,
        CancellationToken cancellationToken)
    {
        ResetPushState();
        List<TDocument> conflicts;
        List<TDocument> eventsToPublish;

        try
        {
            _inPushScope = true;
            conflicts = await pushAction(cancellationToken).ConfigureAwait(false);
            eventsToPublish = conflicts.Count == 0 ? _pendingEvents.ToList() : [];
        }
        catch (DbUpdateConcurrencyException ex)
        {
            var conflictingIds = ExtractConflictingDocumentIds(ex);
            DbContext.ChangeTracker.Clear();
            throw new DocumentConcurrencyException(
                "A concurrent modification was detected while saving replicated documents.",
                conflictingIds,
                ex);
        }
        finally
        {
            _inPushScope = false;
            ResetPushState();
        }

        await PublishEventsAsync(eventsToPublish, cancellationToken).ConfigureAwait(false);
        return conflicts;
    }

    private async Task<List<TDocument>> SaveStandaloneInTransactionAsync(CancellationToken cancellationToken)
    {
        var transaction = await DbContext.Database
            .BeginTransactionAsync(IsolationLevel.ReadCommitted, cancellationToken)
            .ConfigureAwait(false);

        await using (transaction.ConfigureAwait(false))
        {
            try
            {
                await SaveAndStampInActiveTransactionAsync(cancellationToken).ConfigureAwait(false);
                await transaction.CommitAsync(cancellationToken).ConfigureAwait(false);
                return _pendingEvents.ToList();
            }
            catch (DbUpdateConcurrencyException ex)
            {
                var conflictingIds = ExtractConflictingDocumentIds(ex);
                await SafeRollbackAndResetAsync(transaction).ConfigureAwait(false);
                throw new DocumentConcurrencyException(
                    "A concurrent modification was detected while saving replicated documents.",
                    conflictingIds,
                    ex);
            }
            catch (DbUpdateException ex) when (IsSqlServerDuplicateKeyException(ex))
            {
                await HandleDuplicateKeyConflictAsync(ex, transaction, cancellationToken).ConfigureAwait(false);
                throw;
            }
            catch
            {
                await SafeRollbackAndResetAsync(transaction).ConfigureAwait(false);
                throw;
            }
            finally
            {
                ResetPushState();
            }
        }
    }

    private async Task SaveAndStampInActiveTransactionAsync(CancellationToken cancellationToken)
    {
        await DbContext.SaveChangesAsync(cancellationToken).ConfigureAwait(false);

        if (_touchedEntities.Count == 0)
        {
            return;
        }

        await StampDatabaseTimestampsAsync(cancellationToken).ConfigureAwait(false);

        foreach (var entity in _touchedEntities)
        {
            _pendingEvents.Add(MapToDocument(entity));
        }
    }

    private async Task StampDatabaseTimestampsAsync(CancellationToken cancellationToken)
    {
        if (_touchedEntities.Count == 1)
        {
            var entity = _touchedEntities[0];
            var singleId = entity.ReplicatedDocumentId;

            await DbContext.Set<TEntity>()
                .Where(e => EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId)) == singleId)
                .ExecuteUpdateAsync(
                    setters => setters.SetProperty(
                        e => EF.Property<DateTimeOffset>(e, nameof(ISqlServerReplicatedEntity.UpdatedAt)),
                        _ => SqlServerReplicationFunctions.SysDateTimeOffset()),
                    cancellationToken)
                .ConfigureAwait(false);

            var stamped = await DbContext.Set<TEntity>()
                .AsNoTracking()
                .Where(e => EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId)) == singleId)
                .Select(e => new StampedEntityMetadata(
                    EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId)),
                    EF.Property<DateTimeOffset>(e, nameof(ISqlServerReplicatedEntity.UpdatedAt)),
                    EF.Property<byte[]>(e, nameof(ISqlServerReplicatedEntity.RowVersion))))
                .SingleAsync(cancellationToken)
                .ConfigureAwait(false);

            ApplyStampedMetadata(entity, stamped);
            return;
        }

        var touchedIds = _touchedEntities.ConvertAll(e => e.ReplicatedDocumentId);

        await DbContext.Set<TEntity>()
            .Where(e => touchedIds.Contains(EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId))))
            .ExecuteUpdateAsync(
                setters => setters.SetProperty(
                    e => EF.Property<DateTimeOffset>(e, nameof(ISqlServerReplicatedEntity.UpdatedAt)),
                    _ => SqlServerReplicationFunctions.SysDateTimeOffset()),
                cancellationToken)
            .ConfigureAwait(false);

        var stampedById = await DbContext.Set<TEntity>()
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
            if (stampedById.TryGetValue(entity.ReplicatedDocumentId, out var stamped))
            {
                ApplyStampedMetadata(entity, stamped);
            }
        }
    }

    private void ApplyStampedMetadata(TEntity entity, StampedEntityMetadata stamped)
    {
        entity.UpdatedAt = stamped.UpdatedAt;
        entity.RowVersion = stamped.RowVersion;

        var entry = DbContext.Entry(entity);
        if (entry.State == EntityState.Detached)
        {
            return;
        }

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
        if (!_capturedRowVersions.TryGetValue(documentId, out var capturedRowVersion))
        {
            return;
        }

        var entry = DbContext.Entry(existingEntity);
        entry.Property(nameof(ISqlServerReplicatedEntity.RowVersion)).OriginalValue = capturedRowVersion;

        if (!existingEntity.RowVersion.AsSpan().SequenceEqual(capturedRowVersion))
        {
            // Ensure EF Core issues the concurrency-checked UPDATE even if all mapped properties
            // happen to match the winning writer's values.
            entry.Property(nameof(ISqlServerReplicatedEntity.UpdatedAt)).IsModified = true;
        }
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
        var isReplicatedIdKeyConflict = IsReplicatedDocumentIdKeyConflict(exception);

        await SafeRollbackAndResetAsync(transaction).ConfigureAwait(false);

        if (isReplicatedIdKeyConflict)
        {
            throw new DocumentConcurrencyException(
                "A concurrent document creation conflict was detected.",
                addedIds,
                exception);
        }

        if (addedIds.Count == 0)
        {
            return;
        }

        var existingIds = await DbContext.Set<TEntity>()
            .AsNoTracking()
            .Where(e => addedIds.Contains(EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId))))
            .Select(e => EF.Property<Guid>(e, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId)))
            .ToListAsync(cancellationToken)
            .ConfigureAwait(false);

        if (existingIds.Count > 0)
        {
            throw new DocumentConcurrencyException(
                "A concurrent document creation conflict was detected.",
                existingIds,
                exception);
        }
    }

    private List<Guid> ExtractConflictingDocumentIds(DbUpdateException exception)
    {
        var ids = new HashSet<Guid>();

        foreach (var entry in exception.Entries)
        {
            if (entry.Entity is ISqlServerReplicatedEntity replicatedEntity)
            {
                ids.Add(replicatedEntity.ReplicatedDocumentId);
            }
        }

        if (ids.Count == 0)
        {
            foreach (var entity in _touchedEntities)
            {
                ids.Add(entity.ReplicatedDocumentId);
            }
        }

        return [.. ids];
    }

    private bool IsReplicatedDocumentIdKeyConflict(DbUpdateException exception)
    {
        var sqlException = FindSqlException(exception);
        if (sqlException is null)
        {
            return false;
        }

        var entityType = DbContext.Model.FindEntityType(typeof(TEntity));
        var tableName = entityType?.GetTableName();
        if (entityType is null || string.IsNullOrEmpty(tableName))
        {
            return false;
        }

        var storeObject = StoreObjectIdentifier.Table(tableName, entityType.GetSchema());
        const string docIdProperty = nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId);

        foreach (var key in entityType.GetKeys())
        {
            if (key.Properties.Any(p => string.Equals(p.Name, docIdProperty, StringComparison.Ordinal)))
            {
                var keyName = key.GetName(storeObject);
                if (!string.IsNullOrEmpty(keyName)
                    && sqlException.Message.Contains(keyName, StringComparison.OrdinalIgnoreCase))
                {
                    return true;
                }
            }
        }

        foreach (var index in entityType.GetIndexes())
        {
            if (index.IsUnique && index.Properties.Any(p => string.Equals(p.Name, docIdProperty, StringComparison.Ordinal)))
            {
                var indexName = index.GetDatabaseName(storeObject);
                if (!string.IsNullOrEmpty(indexName)
                    && sqlException.Message.Contains(indexName, StringComparison.OrdinalIgnoreCase))
                {
                    return true;
                }
            }
        }

        return false;
    }

    private static bool IsSqlServerDuplicateKeyException(DbUpdateException exception)
    {
        var sqlException = FindSqlException(exception);
        if (sqlException is null)
        {
            return false;
        }

        if (sqlException.Number is SqlServerPrimaryOrUniqueKeyViolation or SqlServerUniqueIndexViolation)
        {
            return true;
        }

        foreach (SqlError error in sqlException.Errors)
        {
            if (error.Number is SqlServerPrimaryOrUniqueKeyViolation or SqlServerUniqueIndexViolation)
            {
                return true;
            }
        }

        return false;
    }

    private static SqlException? FindSqlException(Exception? exception)
    {
        while (exception is not null)
        {
            if (exception is SqlException sqlException)
            {
                return sqlException;
            }

            exception = exception.InnerException;
        }

        return null;
    }

    private async Task SafeRollbackAndResetAsync(IDbContextTransaction transaction)
    {
        try
        {
            await transaction.RollbackAsync(CancellationToken.None).ConfigureAwait(false);
        }
        catch
        {
            // SQL Server may already have aborted/rolled back the transaction on error.
        }

        DbContext.ChangeTracker.Clear();
        ResetPushState();
    }

    private void ResetPushState()
    {
        _capturedRowVersions.Clear();
        _touchedEntities.Clear();
        _touchedEntityIds.Clear();
        _addedDocumentIds.Clear();
        _pendingEvents.Clear();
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
