// src/RxDBDotNet.SqlServer/SqlServerReplicationDiagnostics.cs

using System;
using System.Collections.Generic;
using System.Diagnostics;
using RxDBDotNet.Documents;

namespace RxDBDotNet.SqlServer;

/// <summary>
/// Provides an opt-in, zero-overhead-when-disabled <see cref="DiagnosticListener"/> hook for observing
/// SQL Server commit timestamps, <c>rowversion</c> values, and optimistic concurrency rollbacks.
/// </summary>
public static class SqlServerReplicationDiagnostics
{
    /// <summary>
    /// The <see cref="DiagnosticListener"/> name published by <c>RxDBDotNet.SqlServer</c>.
    /// </summary>
    public const string ListenerName = "RxDBDotNet.SqlServer.Replication";

    /// <summary>
    /// Event emitted immediately after a SQL Server push transaction commits and database-side
    /// <c>SYSDATETIMEOFFSET()</c> timestamps and <c>rowversion</c> values are loaded, before subscription
    /// events are published.
    /// Payload type: <see cref="SqlServerPushCommittedEvent"/>.
    /// </summary>
    public const string PushCommitted = "RxDBDotNet.SqlServer.Replication.Push.Committed";

    /// <summary>
    /// Event emitted when a SQL Server push transaction rolls back due to a <c>rowversion</c>
    /// optimistic concurrency mismatch, missing-entity <see cref="RxDBDotNet.Services.DocumentConcurrencyException"/>,
    /// or duplicate-create unique-key conflict.
    /// Payload type: <see cref="SqlServerPushRolledBackEvent"/>.
    /// </summary>
    public const string PushRolledBack = "RxDBDotNet.SqlServer.Replication.Push.RolledBack";

    private static readonly DiagnosticListener Listener = new(ListenerName);

    internal static bool IsEnabled(string eventName)
    {
        return Listener.IsEnabled(eventName);
    }

    internal static void Write(string eventName, object payload)
    {
        Listener.Write(eventName, payload);
    }

    internal static IReadOnlyList<SqlServerCommittedDocumentSnapshot> CreateCommittedSnapshots<TDocument>(
        IReadOnlyList<TDocument> documents,
        Func<Guid, byte[]> getRowVersion)
        where TDocument : IReplicatedDocument
    {
        var snapshots = new SqlServerCommittedDocumentSnapshot[documents.Count];
        for (var i = 0; i < documents.Count; i++)
        {
            var document = documents[i];
            snapshots[i] = new SqlServerCommittedDocumentSnapshot(
                document.Id,
                document.UpdatedAt,
                document.IsDeleted,
                document.Topics is null ? null : Array.AsReadOnly(document.Topics.ToArray()),
                Convert.ToHexString(getRowVersion(document.Id)),
                document);
        }

        return Array.AsReadOnly(snapshots);
    }
}

/// <summary>
/// Immutable post-commit snapshot of a SQL Server replicated document, including its database-stamped
/// <c>UpdatedAt</c> timestamp and <c>rowversion</c> value.
/// </summary>
public sealed class SqlServerCommittedDocumentSnapshot
{
    internal SqlServerCommittedDocumentSnapshot(
        Guid id,
        DateTimeOffset updatedAt,
        bool isDeleted,
        IReadOnlyList<string>? topics,
        string rowVersionHex,
        IReplicatedDocument document)
    {
        Id = id;
        UpdatedAt = updatedAt;
        IsDeleted = isDeleted;
        Topics = topics;
        RowVersionHex = rowVersionHex;
        Document = document;
    }

    /// <summary>
    /// Gets the document identifier.
    /// </summary>
    public Guid Id { get; }

    /// <summary>
    /// Gets the database-stamped <c>SYSDATETIMEOFFSET()</c> commit timestamp.
    /// </summary>
    public DateTimeOffset UpdatedAt { get; }

    /// <summary>
    /// Gets a value indicating whether the document is soft-deleted.
    /// </summary>
    public bool IsDeleted { get; }

    /// <summary>
    /// Gets the immutable snapshot of topic identifiers associated with the document, if any.
    /// </summary>
    public IReadOnlyList<string>? Topics { get; }

    /// <summary>
    /// Gets the uppercase hexadecimal representation of the committed SQL Server <c>rowversion</c>.
    /// </summary>
    public string RowVersionHex { get; }

    /// <summary>
    /// Gets the committed replicated document instance.
    /// </summary>
    public IReplicatedDocument Document { get; }
}

/// <summary>
/// Diagnostic payload emitted after a SQL Server push transaction commits.
/// </summary>
public sealed class SqlServerPushCommittedEvent
{
    internal SqlServerPushCommittedEvent(
        string documentType,
        Guid? pushId,
        IReadOnlyList<SqlServerCommittedDocumentSnapshot> documents)
    {
        DocumentType = documentType;
        PushId = pushId;
        Documents = documents;
    }

    /// <summary>
    /// Gets the replicated CLR document type name.
    /// </summary>
    public string DocumentType { get; }

    /// <summary>
    /// Gets the correlation identifier of the enclosing push request
    /// (<see cref="RxDBDotNet.Diagnostics.ReplicationDiagnostics.CurrentPushId"/>), or <see langword="null"/>
    /// when core <c>RxDBDotNet.Replication</c> diagnostics are not active.
    /// </summary>
    public Guid? PushId { get; }

    /// <summary>
    /// Gets the committed documents with their database-stamped timestamps and <c>rowversion</c> values.
    /// </summary>
    public IReadOnlyList<SqlServerCommittedDocumentSnapshot> Documents { get; }
}

/// <summary>
/// Diagnostic payload emitted after a SQL Server push transaction rolls back on a concurrency conflict.
/// </summary>
public sealed class SqlServerPushRolledBackEvent
{
    internal SqlServerPushRolledBackEvent(
        string documentType,
        Guid? pushId,
        IReadOnlyList<Guid> conflictingDocumentIds,
        string failureType)
    {
        DocumentType = documentType;
        PushId = pushId;
        ConflictingDocumentIds = conflictingDocumentIds;
        FailureType = failureType;
    }

    /// <summary>
    /// Gets the replicated CLR document type name.
    /// </summary>
    public string DocumentType { get; }

    /// <summary>
    /// Gets the correlation identifier of the enclosing push request
    /// (<see cref="RxDBDotNet.Diagnostics.ReplicationDiagnostics.CurrentPushId"/>), or <see langword="null"/>
    /// when core <c>RxDBDotNet.Replication</c> diagnostics are not active.
    /// </summary>
    public Guid? PushId { get; }

    /// <summary>
    /// Gets the conflicting document identifiers detected during rollback.
    /// </summary>
    public IReadOnlyList<Guid> ConflictingDocumentIds { get; }

    /// <summary>
    /// Gets the underlying exception type name that triggered the rollback.
    /// </summary>
    public string FailureType { get; }
}
