// src/RxDBDotNet/Services/DocumentConcurrencyException.cs

using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Diagnostics.CodeAnalysis;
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
[SuppressMessage(
    "Design",
    "CA1032:Implement standard exception constructors",
    Justification = "DocumentConcurrencyException requires a descriptive message and accepts optional conflicting document identifiers and an inner exception.")]
[SuppressMessage(
    "Design",
    "RCS1194:Implement exception constructors",
    Justification = "DocumentConcurrencyException requires a descriptive message and accepts optional conflicting document identifiers and an inner exception.")]
public class DocumentConcurrencyException : Exception
{
    /// <summary>
    /// Initializes a new instance of the <see cref="DocumentConcurrencyException"/> class
    /// with a specified error message, optional identifiers of conflicting documents, and an optional inner exception.
    /// </summary>
    /// <param name="message">The message that describes the concurrency conflict.</param>
    /// <param name="conflictingDocumentIds">Optional identifiers of the documents involved in the concurrency conflict.</param>
    /// <param name="innerException">Optional exception that is the cause of the current exception.</param>
    public DocumentConcurrencyException(
        string message,
        IEnumerable<Guid>? conflictingDocumentIds = null,
        Exception? innerException = null)
        : base(message, innerException)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(message);

        ConflictingDocumentIds = conflictingDocumentIds is null
            ? Array.Empty<Guid>()
            : new ReadOnlyCollection<Guid>(conflictingDocumentIds.Distinct().ToArray());
    }

    /// <summary>
    /// Gets the deduplicated collection of document identifiers known to be involved in the concurrency conflict.
    /// </summary>
    public IReadOnlyCollection<Guid> ConflictingDocumentIds { get; }
}
