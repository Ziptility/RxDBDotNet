// example/LiveDocs.GraphQLApi/Services/DocumentService.cs

using LiveDocs.GraphQLApi.Data;
using LiveDocs.GraphQLApi.Models.Entities;
using RxDBDotNet.Documents;
using RxDBDotNet.Services;
using RxDBDotNet.SqlServer;

namespace LiveDocs.GraphQLApi.Services;

/// <summary>
///     SQL Server implementation of <see cref="IDocumentService{TDocument}" /> for LiveDocs entities,
///     inheriting RowVersion optimistic concurrency control, <c>MIN_ACTIVE_ROWVERSION()</c> pull visibility,
///     and database-side <c>SYSDATETIMEOFFSET()</c> timestamps from <see cref="SqlServerDocumentService{TDbContext, TEntity, TDocument}" />.
/// </summary>
/// <typeparam name="TEntity">The type of entity in which the replicated document data is stored.</typeparam>
/// <typeparam name="TDocument">The type of replicated document being managed, which must implement <see cref="IReplicatedDocument" />.</typeparam>
public abstract class DocumentService<TEntity, TDocument> : SqlServerDocumentService<LiveDocsDbContext, TEntity, TDocument>
    where TEntity : ReplicatedEntity
    where TDocument : class, IReplicatedDocument
{
    protected DocumentService(LiveDocsDbContext dbContext, IEventPublisher eventPublisher)
        : base(dbContext, eventPublisher)
    {
    }
}
