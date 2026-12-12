using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using LiveDocs.GraphQLApi.Data;
using LiveDocs.GraphQLApi.Models.Entities;
using Microsoft.EntityFrameworkCore;
using RT.Comb;
using RxDBDotNet.Services;

namespace RxDBDotNet.Tests;

public sealed class PreciseDocumentService : IDocumentService<PreciseDocument>
{
    public static readonly DateTimeOffset StoredUpdatedAt =
        new DateTimeOffset(2026, 3, 31, 12, 2, 1, TimeSpan.Zero).AddTicks(4_900_045);

    private readonly LiveDocsDbContext _dbContext;
    private readonly PrecisionTestState _testState;

    public PreciseDocumentService(LiveDocsDbContext dbContext, PrecisionTestState testState)
    {
        _dbContext = dbContext;
        _testState = testState;
    }

    public IQueryable<PreciseDocument> GetQueryableDocuments()
    {
        return _dbContext.Workspaces
            .AsNoTracking()
            .Where(workspace => workspace.Name.StartsWith(_testState.WorkspaceNamePrefix))
            .Select(workspace => new PreciseDocument
            {
                Id = workspace.ReplicatedDocumentId,
                UpdatedAt = workspace.UpdatedAt,
                IsDeleted = workspace.IsDeleted,
#pragma warning disable RCS1077 // EF Core must translate the projection.
                Topics = workspace.Topics.Select(topic => topic.Name).ToList(),
#pragma warning restore RCS1077
            });
    }

    public Task<List<PreciseDocument>> ExecuteQueryAsync(
        IQueryable<PreciseDocument> query,
        CancellationToken cancellationToken)
    {
        return query.ToListAsync(cancellationToken);
    }

    public Task<PreciseDocument?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken)
    {
        return GetQueryableDocuments()
            .SingleOrDefaultAsync(document => document.Id == id, cancellationToken);
    }

    public Task<PreciseDocument> CreateDocumentAsync(PreciseDocument document, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        document.UpdatedAt = StoredUpdatedAt;

        _dbContext.Workspaces.Add(new Workspace
        {
            Id = Provider.Sql.Create(),
            ReplicatedDocumentId = document.Id,
            Name = $"{_testState.WorkspaceNamePrefix}-{document.Id:N}"[..30],
            UpdatedAt = StoredUpdatedAt,
            IsDeleted = document.IsDeleted,
            Topics = document.Topics?.ConvertAll(topic => new Topic { Name = topic }) ?? [],
        });

        return Task.FromResult(document);
    }

    public Task<PreciseDocument> UpdateDocumentAsync(PreciseDocument document, CancellationToken cancellationToken)
    {
        return UpdateDocumentInternalAsync(document, false, cancellationToken);
    }

    public Task<PreciseDocument> MarkAsDeletedAsync(PreciseDocument document, CancellationToken cancellationToken)
    {
        return UpdateDocumentInternalAsync(document, true, cancellationToken);
    }

    public bool AreDocumentsEqual(PreciseDocument document1, PreciseDocument document2)
    {
        return document1.Id == document2.Id
               && document1.UpdatedAt == document2.UpdatedAt
               && document1.IsDeleted == document2.IsDeleted;
    }

    public Task SaveChangesAsync(CancellationToken cancellationToken)
    {
        return _dbContext.SaveChangesAsync(cancellationToken);
    }

    private async Task<PreciseDocument> UpdateDocumentInternalAsync(
        PreciseDocument document,
        bool isDeleted,
        CancellationToken cancellationToken)
    {
        var workspace = await _dbContext.Workspaces
            .SingleAsync(entity => entity.ReplicatedDocumentId == document.Id, cancellationToken);

        workspace.UpdatedAt = StoredUpdatedAt;
        workspace.IsDeleted = isDeleted;
        document.UpdatedAt = StoredUpdatedAt;
        document.IsDeleted = isDeleted;
        return document;
    }
}
