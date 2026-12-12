// src/RxDBDotNet.SqlServer/ISqlServerReplicatedEntity.cs

using System;
using System.Diagnostics.CodeAnalysis;

namespace RxDBDotNet.SqlServer;

/// <summary>
/// Defines the storage contract for an Entity Framework Core entity backed by SQL Server
/// and replicated through <see cref="SqlServerDocumentService{TDbContext, TEntity, TDocument}"/>.
/// </summary>
public interface ISqlServerReplicatedEntity
{
    /// <summary>
    /// Gets the client-assigned replicated document identifier matching <see cref="Documents.IReplicatedDocument.Id"/>.
    /// </summary>
    Guid ReplicatedDocumentId { get; }

    /// <summary>
    /// Gets or sets the server-authoritative timestamp of the last modification to this entity.
    /// </summary>
    DateTimeOffset UpdatedAt { get; set; }

    /// <summary>
    /// Gets or sets a value indicating whether this entity has been soft-deleted.
    /// </summary>
    bool IsDeleted { get; set; }

    /// <summary>
    /// Gets or sets the SQL Server <c>rowversion</c> concurrency token used for optimistic concurrency
    /// control and <c>MIN_ACTIVE_ROWVERSION()</c> pull visibility filtering.
    /// </summary>
    [SuppressMessage(
        "Performance",
        "CA1819:Properties should not return arrays",
        Justification = "EF Core SQL Server rowversion/timestamp concurrency tokens require byte[].")]
    byte[] RowVersion { get; set; }
}
