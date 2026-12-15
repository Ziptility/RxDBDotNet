// src\RxDBDotNet\Resolvers\SubscriptionResolver.cs

using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Runtime.CompilerServices;
using System.Security.Claims;
using System.Threading;
using System.Threading.Tasks;
using HotChocolate;
using HotChocolate.Execution;
using HotChocolate.Resolvers;
using HotChocolate.Subscriptions;
using RxDBDotNet.Diagnostics;
using RxDBDotNet.Documents;
using RxDBDotNet.Models;

namespace RxDBDotNet.Resolvers;

/// <summary>
/// Provides subscription functionality for real-time updates of documents.
/// This class implements the 'event observation' mode of the RxDB replication protocol
/// with a fail-fast approach for reliability and simplicity.
/// </summary>
/// <typeparam name="TDocument">The type of document being replicated.</typeparam>
public class SubscriptionResolver<TDocument> where TDocument : IReplicatedDocument
{
    /// <summary>
    /// Provides a stream of document changes for a subscription.
    /// </summary>
    /// <param name="eventReceiver">The event receiver for document changes.</param>
    /// <param name="topics">Optional topics to filter events.</param>
    /// <param name="context">The active GraphQL resolver context for the subscription.</param>
    /// <param name="cancellationToken">Cancellation token to stop the stream.</param>
    /// <returns>An async enumerable of document changes.</returns>
    /// <exception cref="ArgumentNullException">
    /// When <paramref name="eventReceiver" /> or <paramref name="context" /> is <see langword="null" />.
    /// </exception>
    public virtual IAsyncEnumerable<DocumentPullBulk<TDocument>> DocumentChangedStream(
        ITopicEventReceiver eventReceiver,
        List<string>? topics,
        IResolverContext context,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(eventReceiver);
        ArgumentNullException.ThrowIfNull(context);

        var topicSet = topics is { Count: > 0 }
            ? new HashSet<string>(topics, StringComparer.Ordinal)
            : null;

        return DocumentChangedStreamInternal(eventReceiver, topicSet, context.GetUser(), cancellationToken);
    }

    private static async IAsyncEnumerable<DocumentPullBulk<TDocument>> DocumentChangedStreamInternal(
        ITopicEventReceiver eventReceiver,
        HashSet<string>? topicSet,
        ClaimsPrincipal? currentUser,
        [EnumeratorCancellation] CancellationToken cancellationToken)
    {
        var streamName = $"Stream_{typeof(TDocument).Name}";

        var sourceStream = await SubscribeSerializedAsync(eventReceiver, streamName, cancellationToken)
            .ConfigureAwait(false);

        await using (sourceStream.ConfigureAwait(false))
        {
            await foreach (var result in sourceStream.ReadEventsAsync()
                               .WithCancellation(cancellationToken)
                               .ConfigureAwait(false))
            {
                var filtered = FilterBulkByTopics(result, topicSet);
                if (filtered is not null)
                {
                    if (ReplicationDiagnostics.IsEnabled(ReplicationDiagnostics.SubscriptionDelivered))
                    {
                        ReplicationDiagnostics.Write(
                            ReplicationDiagnostics.SubscriptionDelivered,
                            new ReplicationSubscriptionDeliveredEvent(
                                typeof(TDocument).Name,
                                currentUser,
                                topicSet is null ? ReadOnlyCollection<string>.Empty : Array.AsReadOnly<string>([.. topicSet]),
                                ReplicationDiagnostics.CreateDocumentSnapshots(filtered.Documents),
                                filtered.Checkpoint));
                    }

                    yield return filtered;
                }
            }
        }
    }

    private static async ValueTask<ISourceStream<DocumentPullBulk<TDocument>>> SubscribeSerializedAsync(
        ITopicEventReceiver eventReceiver,
        string streamName,
        CancellationToken cancellationToken)
    {
        // HotChocolate.Subscriptions 13.9.x DefaultTopic<T>.TrySubscribe() acquires a read lock
        // instead of a write lock before mutating its subscriber list, which can drop concurrent
        // subscribers on the same topic. Serialize per-stream registration until upstream 13.x fixes it.
        var streamLock = SubscriptionStreamLock.Get(streamName);
        await streamLock.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            return await eventReceiver
                .SubscribeAsync<DocumentPullBulk<TDocument>>(streamName, cancellationToken)
                .ConfigureAwait(false);
        }
        finally
        {
            streamLock.Release();
        }
    }

    /// <summary>
    /// Filters a broadcast document bulk to only the documents matching the subscribed topics.
    /// Empty document sets are always preserved to maintain checkpoint consistency, and
    /// filtered batches are returned as new instances so shared broadcast bulks are never mutated.
    /// </summary>
    /// <param name="result">The bulk result of the document pull operation.</param>
    /// <param name="topicSet">The set of subscribed topics, or <see langword="null" /> to yield all documents unchanged.</param>
    /// <returns>
    /// The original bulk when empty or unfiltered, a new bulk containing only matching documents when
    /// at least one document matches, or <see langword="null" /> when no documents match.
    /// </returns>
    private static DocumentPullBulk<TDocument>? FilterBulkByTopics(
        DocumentPullBulk<TDocument> result,
        HashSet<string>? topicSet)
    {
        if (result.Documents.Count == 0 || topicSet is null)
        {
            return result; // Always yield empty updates for checkpoint consistency, or unfiltered batches unchanged
        }

        List<TDocument>? matchingDocuments = null;
        foreach (var document in result.Documents)
        {
            if (MatchesAnyTopic(document, topicSet))
            {
                matchingDocuments ??= [];
                matchingDocuments.Add(document);
            }
        }

        if (matchingDocuments is null)
        {
            return null;
        }

        return new DocumentPullBulk<TDocument>
        {
            Documents = matchingDocuments,
            Checkpoint = result.Checkpoint,
        };
    }

    private static bool MatchesAnyTopic(TDocument document, HashSet<string> topicSet)
    {
        if (document.Topics is null || document.Topics.Count == 0)
        {
            return false;
        }

        foreach (var topic in document.Topics)
        {
            if (topicSet.Contains(topic))
            {
                return true;
            }
        }

        return false;
    }
}

file static class SubscriptionStreamLock
{
    private static readonly ConcurrentDictionary<string, SemaphoreSlim> Locks = new(StringComparer.Ordinal);

    internal static SemaphoreSlim Get(string streamName)
    {
        return Locks.GetOrAdd(streamName, static _ => new SemaphoreSlim(1, 1));
    }
}
