// src/RxDBDotNet/Diagnostics/ReplicationDiagnostics.cs

using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Threading;
using RxDBDotNet.Documents;
using RxDBDotNet.Models;

namespace RxDBDotNet.Diagnostics;

/// <summary>
/// Provides an opt-in, zero-overhead-when-disabled <see cref="DiagnosticListener"/> hook for observing
/// RxDBDotNet replication protocol transitions (pull, push categorization/authorization/apply/commit/conflict,
/// and subscription delivery).
/// </summary>
public static class ReplicationDiagnostics
{
    /// <summary>
    /// The <see cref="DiagnosticListener"/> name published by <c>RxDBDotNet</c>.
    /// </summary>
    public const string ListenerName = "RxDBDotNet.Replication";

    /// <summary>
    /// Event emitted after <c>QueryResolver&lt;TDocument&gt;</c> completes a pull request.
    /// Payload type: <see cref="ReplicationPullCompletedEvent"/>.
    /// </summary>
    public const string PullCompleted = "RxDBDotNet.Replication.Pull.Completed";

    /// <summary>
    /// Event emitted when push authorization fails for a required <see cref="Security.Operation"/>.
    /// Payload type: <see cref="ReplicationPushAuthorizationFailedEvent"/>.
    /// </summary>
    public const string PushAuthorizationFailed = "RxDBDotNet.Replication.Push.AuthorizationFailed";

    /// <summary>
    /// Event emitted after push rows have been categorized into conflicts, creates, and updates.
    /// Payload type: <see cref="ReplicationPushCategorizedEvent"/>.
    /// </summary>
    public const string PushCategorized = "RxDBDotNet.Replication.Push.Categorized";

    /// <summary>
    /// Event emitted after batch write authorization succeeds and creates/updates/soft-deletes are staged
    /// prior to persistence commit.
    /// Payload type: <see cref="ReplicationPushAppliedEvent"/>.
    /// </summary>
    public const string PushApplied = "RxDBDotNet.Replication.Push.Applied";

    /// <summary>
    /// Event emitted after <c>IDocumentService&lt;TDocument&gt;.ExecutePushAsync</c> (or its fallback)
    /// completes without throwing after saving creates or updates. For SQL Server post-commit
    /// <c>SYSDATETIMEOFFSET()</c> timestamps and <c>rowversion</c> values emitted before subscription
    /// publication, observe <c>SqlServerReplicationDiagnostics.PushCommitted</c>.
    /// Payload type: <see cref="ReplicationPushCommittedEvent"/>.
    /// </summary>
    public const string PushCommitted = "RxDBDotNet.Replication.Push.Committed";

    /// <summary>
    /// Event emitted after a <see cref="Services.DocumentConcurrencyException"/> is translated into
    /// committed server conflict documents.
    /// Payload type: <see cref="ReplicationPushConcurrencyConflictEvent"/>.
    /// </summary>
    public const string PushConcurrencyConflict = "RxDBDotNet.Replication.Push.ConcurrencyConflict";

    /// <summary>
    /// Event emitted immediately before a subscription bulk (unfiltered or topic-filtered) is yielded to a subscriber.
    /// Payload type: <see cref="ReplicationSubscriptionDeliveredEvent"/>.
    /// </summary>
    public const string SubscriptionDelivered = "RxDBDotNet.Replication.Subscription.Delivered";

    private static readonly DiagnosticListener Listener = new(ListenerName);
    private static readonly AsyncLocal<Guid?> ActivePushId = new();

    /// <summary>
    /// Gets the correlation identifier for the active push request when diagnostics are enabled,
    /// or <see langword="null"/> outside an observed push scope.
    /// </summary>
    public static Guid? CurrentPushId => ActivePushId.Value;

    internal static bool IsEnabled()
    {
        return Listener.IsEnabled();
    }

    internal static bool IsEnabled(string eventName)
    {
        return Listener.IsEnabled(eventName);
    }

    internal static void Write(string eventName, object payload)
    {
        Listener.Write(eventName, payload);
    }

    internal static Guid? BeginPushScope()
    {
        var previous = ActivePushId.Value;
        ActivePushId.Value = Guid.NewGuid();
        return previous;
    }

    internal static void EndPushScope(Guid? previous)
    {
        ActivePushId.Value = previous;
    }

    internal static ReplicationDocumentSnapshot CreateDocumentSnapshot<TDocument>(TDocument document)
        where TDocument : IReplicatedDocument
    {
        return new ReplicationDocumentSnapshot(
            document.Id,
            document.UpdatedAt,
            document.IsDeleted,
            document.Topics is null ? ReadOnlyCollection<string>.Empty : Array.AsReadOnly(document.Topics.ToArray()),
            document);
    }

    internal static IReadOnlyList<ReplicationDocumentSnapshot> CreateDocumentSnapshots<TDocument>(
        IReadOnlyList<TDocument> documents)
        where TDocument : IReplicatedDocument
    {
        var snapshots = new ReplicationDocumentSnapshot[documents.Count];
        for (var i = 0; i < documents.Count; i++)
        {
            snapshots[i] = CreateDocumentSnapshot(documents[i]);
        }

        return Array.AsReadOnly(snapshots);
    }

    internal static IReadOnlyList<ReplicationPushRowSnapshot> CreatePushRowSnapshots<TDocument>(
        IReadOnlyList<DocumentPushRow<TDocument>?> rows)
        where TDocument : class, IReplicatedDocument
    {
        var snapshots = new List<ReplicationPushRowSnapshot>(rows.Count);
        foreach (var row in rows)
        {
            if (row is null)
            {
                continue;
            }

            snapshots.Add(new ReplicationPushRowSnapshot(
                row.NewDocumentState.Id,
                row.AssumedMasterState is null ? null : CreateDocumentSnapshot(row.AssumedMasterState),
                CreateDocumentSnapshot(row.NewDocumentState)));
        }

        return snapshots.AsReadOnly();
    }
}
