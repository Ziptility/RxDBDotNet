// src/RxDBDotNet/Services/DocumentConcurrencyException.cs

using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Linq;

namespace RxDBDotNet.Services;

/// <summary>
/// Exception thrown by an <see cref="IDocumentService{TDocument}"/> implementation when a push
/// encounters an optimistic concurrency violation or concurrent duplicate-create conflict in the
/// underlying data store.
/// </summary>
/// <remarks>
/// When caught by <see cref="Resolvers.MutationResolver{TDocument}"/> outside
/// <see cref="IDocumentService{TDocument}.ExecutePushAsync"/>, the resolver re-reads the latest
/// committed server state (scoped to <see cref="ConflictingDocumentIds"/> when populated, or batch
/// document identifiers otherwise) and returns the conflicting document(s) as standard RxDB push
/// conflicts. If no conflicting documents can be resolved on re-read, the resolver rethrows this
/// exception rather than returning an empty conflict list.
/// </remarks>
public class DocumentConcurrencyException : Exception
{
    private const string DefaultMessage = "A concurrency conflict occurred while persisting replicated documents.";

    /// <summary>
    /// Initializes a new instance of the <see cref="DocumentConcurrencyException"/> class.
    /// </summary>
    public DocumentConcurrencyException()
        : base(DefaultMessage)
    {
        ConflictingDocumentIds = Array.Empty<Guid>();
    }

    /// <summary>
    /// Initializes a new instance of the <see cref="DocumentConcurrencyException"/> class
    /// with a specified error message.
    /// </summary>
    /// <param name="message">The message that describes the concurrency conflict.</param>
    public DocumentConcurrencyException(string? message)
        : base(string.IsNullOrWhiteSpace(message) ? DefaultMessage : message)
    {
        ConflictingDocumentIds = Array.Empty<Guid>();
    }

    /// <summary>
    /// Initializes a new instance of the <see cref="DocumentConcurrencyException"/> class
    /// with a specified error message and a reference to the inner exception that is the cause of this exception.
    /// </summary>
    /// <param name="message">The message that describes the concurrency conflict.</param>
    /// <param name="innerException">The exception that is the cause of the current exception.</param>
    public DocumentConcurrencyException(string? message, Exception? innerException)
        : base(string.IsNullOrWhiteSpace(message) ? DefaultMessage : message, innerException)
    {
        ConflictingDocumentIds = Array.Empty<Guid>();
    }

    /// <summary>
    /// Initializes a new instance of the <see cref="DocumentConcurrencyException"/> class
    /// with a specified error message and the identifiers of the conflicting documents.
    /// </summary>
    /// <param name="message">The message that describes the concurrency conflict.</param>
    /// <param name="conflictingDocumentIds">The identifiers of the documents involved in the concurrency conflict.</param>
    public DocumentConcurrencyException(
        string? message,
        IEnumerable<Guid> conflictingDocumentIds)
        : this(message, conflictingDocumentIds, innerException: null)
    {
    }

    /// <summary>
    /// Initializes a new instance of the <see cref="DocumentConcurrencyException"/> class
    /// with a specified error message, the identifiers of the conflicting documents, and an inner exception.
    /// </summary>
    /// <param name="message">The message that describes the concurrency conflict.</param>
    /// <param name="conflictingDocumentIds">The identifiers of the documents involved in the concurrency conflict.</param>
    /// <param name="innerException">The exception that is the cause of the current exception.</param>
    public DocumentConcurrencyException(
        string? message,
        IEnumerable<Guid>? conflictingDocumentIds,
        Exception? innerException)
        : base(string.IsNullOrWhiteSpace(message) ? DefaultMessage : message, innerException)
    {
        if (conflictingDocumentIds is null)
        {
            ConflictingDocumentIds = Array.Empty<Guid>();
            return;
        }

        var deduplicated = conflictingDocumentIds.Distinct().ToArray();
        ConflictingDocumentIds = deduplicated.Length == 0
            ? Array.Empty<Guid>()
            : new ReadOnlyCollection<Guid>(deduplicated);
    }

    /// <summary>
    /// Gets the deduplicated collection of document identifiers known to be involved in the concurrency conflict.
    /// </summary>
    public IReadOnlyCollection<Guid> ConflictingDocumentIds { get; }
}
