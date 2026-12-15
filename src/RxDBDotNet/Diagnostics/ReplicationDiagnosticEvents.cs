// src/RxDBDotNet/Diagnostics/ReplicationDiagnosticEvents.cs

using System;
using System.Collections.Generic;
using System.Security.Claims;
using RxDBDotNet.Documents;
using RxDBDotNet.Models;
using RxDBDotNet.Security;

namespace RxDBDotNet.Diagnostics;

/// <summary>
/// Immutable point-in-time snapshot of a replicated document observed at a protocol transition boundary.
/// </summary>
public sealed class ReplicationDocumentSnapshot
{
    internal ReplicationDocumentSnapshot(
        Guid id,
        DateTimeOffset updatedAt,
        bool isDeleted,
        IReadOnlyList<string> topics,
        IReplicatedDocument document)
    {
        Id = id;
        UpdatedAt = updatedAt;
        IsDeleted = isDeleted;
        Topics = topics;
        Document = document;
    }

    /// <summary>
    /// Gets the document identifier.
    /// </summary>
    public Guid Id { get; }

    /// <summary>
    /// Gets the document's <see cref="IReplicatedDocument.UpdatedAt"/> value at the moment of observation.
    /// </summary>
    public DateTimeOffset UpdatedAt { get; }

    /// <summary>
    /// Gets a value indicating whether the document is soft-deleted.
    /// </summary>
    public bool IsDeleted { get; }

    /// <summary>
    /// Gets the snapshot of topic identifiers associated with the document.
    /// </summary>
    public IReadOnlyList<string> Topics { get; }

    /// <summary>
    /// Gets the underlying replicated document instance.
    /// </summary>
    public IReplicatedDocument Document { get; }
}

/// <summary>
/// Immutable snapshot of an incoming push row submitted by a client.
/// </summary>
public sealed class ReplicationPushRowSnapshot
{
    internal ReplicationPushRowSnapshot(
        Guid documentId,
        ReplicationDocumentSnapshot? assumedMasterState,
        ReplicationDocumentSnapshot newDocumentState)
    {
        DocumentId = documentId;
        AssumedMasterState = assumedMasterState;
        NewDocumentState = newDocumentState;
    }

    /// <summary>
    /// Gets the identifier of the document targeted by this push row.
    /// </summary>
    public Guid DocumentId { get; }

    /// <summary>
    /// Gets the client's assumed master state, or <see langword="null"/> for a create row.
    /// </summary>
    public ReplicationDocumentSnapshot? AssumedMasterState { get; }

    /// <summary>
    /// Gets the new document state submitted by the client.
    /// </summary>
    public ReplicationDocumentSnapshot NewDocumentState { get; }
}

/// <summary>
/// Diagnostic payload emitted when a pull request completes.
/// </summary>
public sealed class ReplicationPullCompletedEvent
{
    internal ReplicationPullCompletedEvent(
        string documentType,
        ClaimsPrincipal? principal,
        Checkpoint? inputCheckpoint,
        int limit,
        IReadOnlyList<ReplicationDocumentSnapshot> documents,
        Checkpoint outputCheckpoint)
    {
        DocumentType = documentType;
        Principal = principal;
        InputCheckpoint = inputCheckpoint;
        Limit = limit;
        Documents = documents;
        OutputCheckpoint = outputCheckpoint;
    }

    /// <summary>
    /// Gets the replicated CLR document type name.
    /// </summary>
    public string DocumentType { get; }

    /// <summary>
    /// Gets the caller principal associated with the GraphQL request, if any.
    /// </summary>
    public ClaimsPrincipal? Principal { get; }

    /// <summary>
    /// Gets the incoming pull checkpoint, or <see langword="null"/> on an initial pull.
    /// </summary>
    public Checkpoint? InputCheckpoint { get; }

    /// <summary>
    /// Gets the requested batch limit.
    /// </summary>
    public int Limit { get; }

    /// <summary>
    /// Gets the ordered list of documents returned by the pull request.
    /// </summary>
    public IReadOnlyList<ReplicationDocumentSnapshot> Documents { get; }

    /// <summary>
    /// Gets the checkpoint returned to the client.
    /// </summary>
    public Checkpoint OutputCheckpoint { get; }
}

/// <summary>
/// Diagnostic payload emitted when a push authorization check fails.
/// </summary>
public sealed class ReplicationPushAuthorizationFailedEvent
{
    internal ReplicationPushAuthorizationFailedEvent(
        string documentType,
        Guid? pushId,
        ClaimsPrincipal? principal,
        Operation operation,
        string failureType)
    {
        DocumentType = documentType;
        PushId = pushId;
        Principal = principal;
        Operation = operation;
        FailureType = failureType;
    }

    /// <summary>
    /// Gets the replicated CLR document type name.
    /// </summary>
    public string DocumentType { get; }

    /// <summary>
    /// Gets the correlation identifier for the push request.
    /// </summary>
    public Guid? PushId { get; }

    /// <summary>
    /// Gets the caller principal associated with the push request, if any.
    /// </summary>
    public ClaimsPrincipal? Principal { get; }

    /// <summary>
    /// Gets the operation whose authorization requirement failed.
    /// </summary>
    public Operation Operation { get; }

    /// <summary>
    /// Gets the exception type name raised by authorization.
    /// </summary>
    public string FailureType { get; }
}

/// <summary>
/// Diagnostic payload emitted after push rows are categorized against stored server state.
/// </summary>
public sealed class ReplicationPushCategorizedEvent
{
    internal ReplicationPushCategorizedEvent(
        string documentType,
        Guid? pushId,
        ClaimsPrincipal? principal,
        IReadOnlyList<ReplicationPushRowSnapshot> rows,
        IReadOnlyList<ReplicationDocumentSnapshot> conflicts,
        IReadOnlyList<ReplicationDocumentSnapshot> creates,
        IReadOnlyList<ReplicationDocumentSnapshot> updates)
    {
        DocumentType = documentType;
        PushId = pushId;
        Principal = principal;
        Rows = rows;
        Conflicts = conflicts;
        Creates = creates;
        Updates = updates;
    }

    /// <summary>
    /// Gets the replicated CLR document type name.
    /// </summary>
    public string DocumentType { get; }

    /// <summary>
    /// Gets the correlation identifier for the push request.
    /// </summary>
    public Guid? PushId { get; }

    /// <summary>
    /// Gets the caller principal associated with the push request, if any.
    /// </summary>
    public ClaimsPrincipal? Principal { get; }

    /// <summary>
    /// Gets the non-null push rows categorized in this request.
    /// </summary>
    public IReadOnlyList<ReplicationPushRowSnapshot> Rows { get; }

    /// <summary>
    /// Gets the conflicting server documents detected during categorization.
    /// </summary>
    public IReadOnlyList<ReplicationDocumentSnapshot> Conflicts { get; }

    /// <summary>
    /// Gets the documents categorized as creates.
    /// </summary>
    public IReadOnlyList<ReplicationDocumentSnapshot> Creates { get; }

    /// <summary>
    /// Gets the documents categorized as updates or soft deletes.
    /// </summary>
    public IReadOnlyList<ReplicationDocumentSnapshot> Updates { get; }
}

/// <summary>
/// Diagnostic payload emitted after batch write authorization succeeds and mutations are staged.
/// </summary>
public sealed class ReplicationPushAppliedEvent
{
    internal ReplicationPushAppliedEvent(
        string documentType,
        Guid? pushId,
        ClaimsPrincipal? principal,
        IReadOnlyList<ReplicationDocumentSnapshot> creates,
        IReadOnlyList<ReplicationDocumentSnapshot> updates)
    {
        DocumentType = documentType;
        PushId = pushId;
        Principal = principal;
        Creates = creates;
        Updates = updates;
    }

    /// <summary>
    /// Gets the replicated CLR document type name.
    /// </summary>
    public string DocumentType { get; }

    /// <summary>
    /// Gets the correlation identifier for the push request.
    /// </summary>
    public Guid? PushId { get; }

    /// <summary>
    /// Gets the caller principal associated with the push request, if any.
    /// </summary>
    public ClaimsPrincipal? Principal { get; }

    /// <summary>
    /// Gets the created documents staged for persistence.
    /// </summary>
    public IReadOnlyList<ReplicationDocumentSnapshot> Creates { get; }

    /// <summary>
    /// Gets the updated or soft-deleted documents staged for persistence.
    /// </summary>
    public IReadOnlyList<ReplicationDocumentSnapshot> Updates { get; }
}

/// <summary>
/// Diagnostic payload emitted after <c>IDocumentService&lt;TDocument&gt;.ExecutePushAsync</c>
/// (or its fallback) completes without throwing for a push batch that saved changes.
/// </summary>
public sealed class ReplicationPushCommittedEvent
{
    internal ReplicationPushCommittedEvent(
        string documentType,
        Guid? pushId,
        ClaimsPrincipal? principal,
        IReadOnlyList<ReplicationDocumentSnapshot> creates,
        IReadOnlyList<ReplicationDocumentSnapshot> updates)
    {
        DocumentType = documentType;
        PushId = pushId;
        Principal = principal;
        Creates = creates;
        Updates = updates;
    }

    /// <summary>
    /// Gets the replicated CLR document type name.
    /// </summary>
    public string DocumentType { get; }

    /// <summary>
    /// Gets the correlation identifier for the push request.
    /// </summary>
    public Guid? PushId { get; }

    /// <summary>
    /// Gets the caller principal associated with the push request, if any.
    /// </summary>
    public ClaimsPrincipal? Principal { get; }

    /// <summary>
    /// Gets the created documents committed in this batch.
    /// </summary>
    public IReadOnlyList<ReplicationDocumentSnapshot> Creates { get; }

    /// <summary>
    /// Gets the updated or soft-deleted documents committed in this batch.
    /// </summary>
    public IReadOnlyList<ReplicationDocumentSnapshot> Updates { get; }
}

/// <summary>
/// Diagnostic payload emitted when an optimistic concurrency conflict is resolved into RxDB conflict rows.
/// </summary>
public sealed class ReplicationPushConcurrencyConflictEvent
{
    internal ReplicationPushConcurrencyConflictEvent(
        string documentType,
        Guid? pushId,
        ClaimsPrincipal? principal,
        IReadOnlyCollection<Guid> conflictingDocumentIds,
        IReadOnlyList<ReplicationDocumentSnapshot> returnedConflicts)
    {
        DocumentType = documentType;
        PushId = pushId;
        Principal = principal;
        ConflictingDocumentIds = conflictingDocumentIds;
        ReturnedConflicts = returnedConflicts;
    }

    /// <summary>
    /// Gets the replicated CLR document type name.
    /// </summary>
    public string DocumentType { get; }

    /// <summary>
    /// Gets the correlation identifier for the push request.
    /// </summary>
    public Guid? PushId { get; }

    /// <summary>
    /// Gets the caller principal associated with the push request, if any.
    /// </summary>
    public ClaimsPrincipal? Principal { get; }

    /// <summary>
    /// Gets the document identifiers reported by <see cref="Services.DocumentConcurrencyException"/>.
    /// </summary>
    public IReadOnlyCollection<Guid> ConflictingDocumentIds { get; }

    /// <summary>
    /// Gets the committed server documents returned to the client as RxDB conflicts.
    /// </summary>
    public IReadOnlyList<ReplicationDocumentSnapshot> ReturnedConflicts { get; }
}

/// <summary>
/// Diagnostic payload emitted immediately before a subscription bulk is yielded to a subscriber.
/// </summary>
public sealed class ReplicationSubscriptionDeliveredEvent
{
    internal ReplicationSubscriptionDeliveredEvent(
        string documentType,
        ClaimsPrincipal? principal,
        IReadOnlyList<string> subscribedTopics,
        IReadOnlyList<ReplicationDocumentSnapshot> documents,
        Checkpoint checkpoint)
    {
        DocumentType = documentType;
        Principal = principal;
        SubscribedTopics = subscribedTopics;
        Documents = documents;
        Checkpoint = checkpoint;
    }

    /// <summary>
    /// Gets the replicated CLR document type name.
    /// </summary>
    public string DocumentType { get; }

    /// <summary>
    /// Gets the subscriber principal associated with the GraphQL subscription, if any.
    /// </summary>
    public ClaimsPrincipal? Principal { get; }

    /// <summary>
    /// Gets the subscriber's topic filter, or an empty list for an unfiltered subscription.
    /// </summary>
    public IReadOnlyList<string> SubscribedTopics { get; }

    /// <summary>
    /// Gets the documents yielded in this subscription payload.
    /// </summary>
    public IReadOnlyList<ReplicationDocumentSnapshot> Documents { get; }

    /// <summary>
    /// Gets the checkpoint accompanying the subscription payload.
    /// </summary>
    public Checkpoint Checkpoint { get; }
}
