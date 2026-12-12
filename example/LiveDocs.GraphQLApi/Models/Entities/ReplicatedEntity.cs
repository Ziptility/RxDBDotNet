// example/LiveDocs.GraphQLApi/Models/Entities/ReplicatedEntity.cs

using System;
using System.Collections.Generic;
using System.ComponentModel.DataAnnotations;
using System.Diagnostics.CodeAnalysis;
using RxDBDotNet.SqlServer;

namespace LiveDocs.GraphQLApi.Models.Entities;

/// <summary>
///     Base class for an entity that is replicated via RxDBDotNet.
/// </summary>
public abstract class ReplicatedEntity : ISqlServerReplicatedEntity
{
    /// <summary>
    /// The primary key for this entity.
    /// </summary>
    [Required]
    public required Guid Id { get; init; }

    /// <summary>
    /// The client-assigned identifier for this entity.
    /// This property is used for client-side identification and replication purposes.
    /// </summary>
    [Required]
    public required Guid ReplicatedDocumentId { get; init; }

    /// <summary>
    /// A value indicating whether the entity has been marked as deleted.
    /// </summary>
    [Required]
    public required bool IsDeleted { get; set; }

    /// <summary>
    /// The timestamp of the last update to the entity.
    /// </summary>
    [Required]
    public required DateTimeOffset UpdatedAt { get; set; }

    /// <summary>
    /// The SQL Server <c>rowversion</c> concurrency token used for optimistic concurrency control
    /// and <c>MIN_ACTIVE_ROWVERSION()</c> pull visibility.
    /// </summary>
    [Timestamp]
    [SuppressMessage(
        "Performance",
        "CA1819:Properties should not return arrays",
        Justification = "EF Core SQL Server rowversion/timestamp concurrency tokens require byte[].")]
    public byte[] RowVersion { get; set; } = [];

    /// <summary>
    /// A list of topics to publish events to when an instance is upserted.
    /// </summary>
    [Required]
    public required List<Topic> Topics { get; init; }
}
