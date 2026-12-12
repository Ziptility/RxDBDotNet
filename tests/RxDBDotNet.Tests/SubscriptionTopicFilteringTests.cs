using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.CompilerServices;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using FluentAssertions;
using HotChocolate;
using HotChocolate.Execution;
using HotChocolate.Resolvers;
using HotChocolate.Subscriptions;
using Microsoft.Extensions.DependencyInjection;
using Moq;
using RxDBDotNet.Extensions;
using RxDBDotNet.Models;
using RxDBDotNet.Resolvers;
using RxDBDotNet.Services;
using RxDBDotNet.Tests.Subscriptions;

namespace RxDBDotNet.Tests;

public sealed class SubscriptionTopicFilteringTests
{
    [Fact]
    public async Task DocumentChangedStream_MixedTopicBulk_ShouldYieldOnlyMatchingDocumentsWithoutMutatingSharedBulk()
    {
        // Arrange
        var resolver = new SubscriptionResolver<TenantStreamDocument>();
        var checkpoint = new Checkpoint
        {
            LastDocumentId = Guid.NewGuid(),
            UpdatedAt = new DateTimeOffset(2026, 4, 20, 12, 0, 0, TimeSpan.Zero),
        };

        var docA = CreateDocument(["t1"]);
        var docB = CreateDocument(["t2"]);
        var docBoth = CreateDocument(["t1", "t2"]);
        var docUpper = CreateDocument(["T1"]);
        var docEmptyTopics = CreateDocument([]);
        var docNullTopics = CreateDocument(null);

        var sharedBulk = new DocumentPullBulk<TenantStreamDocument>
        {
            Documents = [docA, docB, docBoth, docUpper, docEmptyTopics, docNullTopics],
            Checkpoint = checkpoint,
        };

        var receiverT1 = CreateReceiver(sharedBulk);
        var receiverT2 = CreateReceiver(sharedBulk);
        var context = new Mock<IResolverContext>().Object;

        // Act
        var resultsT1 = await CollectAllAsync(
            resolver.DocumentChangedStream(receiverT1, ["t1"], context, CancellationToken.None));
        var resultsT2 = await CollectAllAsync(
            resolver.DocumentChangedStream(receiverT2, ["t2"], context, CancellationToken.None));

        // Assert: each subscriber receives only its matching documents in a new DocumentPullBulk
        resultsT1.Should().HaveCount(1);
        resultsT1[0].Should().NotBeSameAs(sharedBulk);
        resultsT1[0].Documents.Should().NotBeSameAs(sharedBulk.Documents);
        resultsT1[0].Documents.Select(d => d.Id).Should().Equal(docA.Id, docBoth.Id);
        resultsT1[0].Checkpoint.Should().BeSameAs(checkpoint);

        resultsT2.Should().HaveCount(1);
        resultsT2[0].Should().NotBeSameAs(sharedBulk);
        resultsT2[0].Documents.Should().NotBeSameAs(sharedBulk.Documents);
        resultsT2[0].Documents.Select(d => d.Id).Should().Equal(docB.Id, docBoth.Id);
        resultsT2[0].Checkpoint.Should().BeSameAs(checkpoint);

        // Assert: original shared broadcast bulk was never mutated
        sharedBulk.Documents.Select(d => d.Id).Should().Equal(
            docA.Id,
            docB.Id,
            docBoth.Id,
            docUpper.Id,
            docEmptyTopics.Id,
            docNullTopics.Id);
    }

    [Fact]
    public async Task DocumentChangedStream_NonEmptyBulkWithNoMatchingTopics_ShouldSkipYielding()
    {
        // Arrange
        var resolver = new SubscriptionResolver<TenantStreamDocument>();
        var unmatchedBulk = new DocumentPullBulk<TenantStreamDocument>
        {
            Documents = [CreateDocument(["t2"]), CreateDocument(null), CreateDocument([])],
            Checkpoint = new Checkpoint
            {
                LastDocumentId = Guid.NewGuid(),
                UpdatedAt = new DateTimeOffset(2026, 4, 20, 12, 0, 1, TimeSpan.Zero),
            },
        };
        var matchingDoc = CreateDocument(["t1"]);
        var matchingBulk = new DocumentPullBulk<TenantStreamDocument>
        {
            Documents = [matchingDoc],
            Checkpoint = new Checkpoint
            {
                LastDocumentId = matchingDoc.Id,
                UpdatedAt = matchingDoc.UpdatedAt,
            },
        };

        var receiver = CreateReceiver(unmatchedBulk, matchingBulk);
        var context = new Mock<IResolverContext>().Object;

        // Act
        var results = await CollectAllAsync(
            resolver.DocumentChangedStream(receiver, ["t1"], context, CancellationToken.None));

        // Assert
        results.Should().HaveCount(1);
        results[0].Documents.Select(d => d.Id).Should().Equal(matchingDoc.Id);
        results[0].Checkpoint.Should().BeSameAs(matchingBulk.Checkpoint);
    }

    [Fact]
    public async Task DocumentChangedStream_EmptyBulk_ShouldStillYieldForCheckpointConsistency()
    {
        // Arrange
        var resolver = new SubscriptionResolver<TenantStreamDocument>();
        var emptyBulk = new DocumentPullBulk<TenantStreamDocument>
        {
            Documents = [],
            Checkpoint = new Checkpoint
            {
                LastDocumentId = Guid.NewGuid(),
                UpdatedAt = new DateTimeOffset(2026, 4, 20, 12, 0, 2, TimeSpan.Zero),
            },
        };

        var receiver = CreateReceiver(emptyBulk);
        var context = new Mock<IResolverContext>().Object;

        // Act
        var results = await CollectAllAsync(
            resolver.DocumentChangedStream(receiver, ["t1"], context, CancellationToken.None));

        // Assert
        results.Should().HaveCount(1);
        results[0].Should().BeSameAs(emptyBulk);
        results[0].Documents.Should().BeEmpty();
        results[0].Checkpoint.Should().BeSameAs(emptyBulk.Checkpoint);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task DocumentChangedStream_NullOrEmptyTopics_ShouldYieldAllDocumentsUnchanged(bool useNullTopics)
    {
        // Arrange
        var resolver = new SubscriptionResolver<TenantStreamDocument>();
        var docA = CreateDocument(["t1"]);
        var docB = CreateDocument(["t2"]);
        var docNone = CreateDocument(null);
        var bulk = new DocumentPullBulk<TenantStreamDocument>
        {
            Documents = [docA, docB, docNone],
            Checkpoint = new Checkpoint
            {
                LastDocumentId = docNone.Id,
                UpdatedAt = docNone.UpdatedAt,
            },
        };

        var receiver = CreateReceiver(bulk);
        var context = new Mock<IResolverContext>().Object;
        List<string>? topics = useNullTopics ? null : [];

        // Act
        var results = await CollectAllAsync(
            resolver.DocumentChangedStream(receiver, topics, context, CancellationToken.None));

        // Assert
        results.Should().HaveCount(1);
        results[0].Should().BeSameAs(bulk);
        results[0].Documents.Select(d => d.Id).Should().Equal(docA.Id, docB.Id, docNone.Id);
    }

    [Fact]
    public async Task DocumentChangedStream_CallerMutatesTopicsAfterSubscribing_ShouldUseInitialSnapshot()
    {
        // Arrange
        var resolver = new SubscriptionResolver<TenantStreamDocument>();
        var docA = CreateDocument(["t1"]);
        var docB = CreateDocument(["t2"]);
        var bulk = new DocumentPullBulk<TenantStreamDocument>
        {
            Documents = [docA, docB],
            Checkpoint = new Checkpoint
            {
                LastDocumentId = docB.Id,
                UpdatedAt = docB.UpdatedAt,
            },
        };

        var receiver = CreateReceiver(bulk);
        var context = new Mock<IResolverContext>().Object;
        var topics = new List<string> { "t1" };

        // Act: obtain stream, then mutate caller list before enumerating
        var stream = resolver.DocumentChangedStream(receiver, topics, context, CancellationToken.None);
        topics.Add("t2");

        var results = await CollectAllAsync(stream);

        // Assert: only "t1" from the initial subscription snapshot matches
        results.Should().HaveCount(1);
        results[0].Documents.Select(d => d.Id).Should().Equal(docA.Id);
    }

    [Fact]
    public async Task GraphQLSubscription_MixedTopicBulk_ShouldIsolateConcurrentSubscribersByTopic()
    {
        // Arrange
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<TenantStreamDocument>, EmptyDocumentService>();
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<TenantStreamDocument>()
            .AddInMemorySubscriptions();

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();
        var eventSender = provider.GetRequiredService<ITopicEventSender>();

        const string subT1 = """
            subscription {
              streamTenantStreamDocument(topics: ["t1"]) {
                documents {
                  id
                  topics
                }
                checkpoint {
                  lastDocumentId
                }
              }
            }
            """;

        const string subT2 = """
            subscription {
              streamTenantStreamDocument(topics: ["t2"]) {
                documents {
                  id
                  topics
                }
                checkpoint {
                  lastDocumentId
                }
              }
            }
            """;

        var streamT1 = (await executor.ExecuteAsync(subT1)).ExpectResponseStream();
        var streamT2 = (await executor.ExecuteAsync(subT2)).ExpectResponseStream();

        var docA = CreateDocument(["t1"]);
        var docB = CreateDocument(["t2"]);
        var sharedBulk = new DocumentPullBulk<TenantStreamDocument>
        {
            Documents = [docA, docB],
            Checkpoint = new Checkpoint
            {
                LastDocumentId = docB.Id,
                UpdatedAt = docB.UpdatedAt,
            },
        };

        // Act: start both concurrent readers, then broadcast a single mixed-topic DocumentPullBulk
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        await using var enumT1 = streamT1.ReadResultsAsync().GetAsyncEnumerator(cts.Token);
        await using var enumT2 = streamT2.ReadResultsAsync().GetAsyncEnumerator(cts.Token);

        var nextT1 = enumT1.MoveNextAsync().AsTask();
        var nextT2 = enumT2.MoveNextAsync().AsTask();

        await eventSender.SendAsync($"Stream_{nameof(TenantStreamDocument)}", sharedBulk, cts.Token);

        (await nextT1).Should().BeTrue();
        (await nextT2).Should().BeTrue();

        // Assert
        using var jsonT1 = JsonDocument.Parse(enumT1.Current.ToJson());
        using var jsonT2 = JsonDocument.Parse(enumT2.Current.ToJson());

        jsonT1.RootElement.TryGetProperty("errors", out _).Should().BeFalse(jsonT1.RootElement.GetRawText());
        jsonT2.RootElement.TryGetProperty("errors", out _).Should().BeFalse(jsonT2.RootElement.GetRawText());

        var docsT1 = jsonT1.RootElement.GetProperty("data").GetProperty("streamTenantStreamDocument").GetProperty("documents");
        docsT1.GetArrayLength().Should().Be(1);
        docsT1[0].GetProperty("id").GetGuid().Should().Be(docA.Id);

        var docsT2 = jsonT2.RootElement.GetProperty("data").GetProperty("streamTenantStreamDocument").GetProperty("documents");
        docsT2.GetArrayLength().Should().Be(1);
        docsT2[0].GetProperty("id").GetGuid().Should().Be(docB.Id);

        // Shared broadcast bulk remains intact
        sharedBulk.Documents.Select(d => d.Id).Should().Equal(docA.Id, docB.Id);
    }

    [Fact]
    public async Task DocumentChangedStream_ConcurrentSubscribersOnRealPubSub_ShouldDeliverEventToEverySubscriber()
    {
        // Arrange: regression test for HotChocolate 13.9.21 DefaultTopic<TMessage>.TrySubscribe()
        // taking EnterReadLock() around List<Channel<T>>.Add, which drops subscribers when multiple
        // clients subscribe concurrently to the same stream unless SubscriptionResolver serializes
        // underlying SubscribeAsync registration per stream.
        const int rounds = 50;
        const int concurrentSubscribers = 16;

        var services = new ServiceCollection();
        services.AddGraphQLServer()
            .AddInMemorySubscriptions();

        await using var provider = services.BuildServiceProvider();
        var eventReceiver = provider.GetRequiredService<ITopicEventReceiver>();
        var eventSender = provider.GetRequiredService<ITopicEventSender>();
        var resolver = new SubscriptionResolver<TenantStreamDocument>();
        var context = new Mock<IResolverContext>().Object;

        var missedSubscribers = 0;

        for (var round = 0; round < rounds && missedSubscribers == 0; round++)
        {
            var readiness = new SubscriptionReadinessTracker(concurrentSubscribers);
            var startGate = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            using var roundCts = new CancellationTokenSource(TimeSpan.FromSeconds(2));

            var docA = CreateDocument(["t1"]);
            var docB = CreateDocument(["t2"]);
            var bulk = new DocumentPullBulk<TenantStreamDocument>
            {
                Documents = [docA, docB],
                Checkpoint = new Checkpoint
                {
                    LastDocumentId = docB.Id,
                    UpdatedAt = docB.UpdatedAt,
                },
            };

            var subscriberTasks = new Task<(bool Delivered, Guid? ReceivedDocId)>[concurrentSubscribers];
            for (var i = 0; i < concurrentSubscribers; i++)
            {
                var subscribedTopic = i % 2 == 0 ? "t1" : "t2";
                subscriberTasks[i] = Task.Run(async () =>
                {
                    await startGate.Task;
                    var signalingReceiver = new ReadinessSignalingReceiver(eventReceiver, readiness);
                    await using var enumerator = resolver
                        .DocumentChangedStream(signalingReceiver, [subscribedTopic], context, roundCts.Token)
                        .GetAsyncEnumerator(roundCts.Token);

                    try
                    {
                        if (!await enumerator.MoveNextAsync())
                        {
                            return (false, (Guid?)null);
                        }

                        var docs = enumerator.Current.Documents;
                        return (docs.Count == 1, docs.Count == 1 ? docs[0].Id : (Guid?)null);
                    }
                    catch (OperationCanceledException)
                    {
                        return (false, (Guid?)null);
                    }
                });
            }

            startGate.SetResult();
            await readiness.WaitAllSubscribedAsync(roundCts.Token);

            await eventSender.SendAsync($"Stream_{nameof(TenantStreamDocument)}", bulk, roundCts.Token);

            var outcomes = await Task.WhenAll(subscriberTasks);
            for (var i = 0; i < concurrentSubscribers; i++)
            {
                var expectedId = i % 2 == 0 ? docA.Id : docB.Id;
                if (!outcomes[i].Delivered || outcomes[i].ReceivedDocId != expectedId)
                {
                    missedSubscribers++;
                }
            }
        }

        // Assert
        missedSubscribers.Should().Be(0, "every concurrent subscriber must stay registered and receive its matching document");
    }

    [Fact]
    public async Task DocumentChangedStream_WhenSubscribeFailsOrCancels_ShouldNotDeadlockOrCorruptSubsequentSubscribers()
    {
        // Arrange
        var resolver = new SubscriptionResolver<TenantStreamDocument>();
        var context = new Mock<IResolverContext>().Object;

        var throwingReceiver = new Mock<ITopicEventReceiver>();
        throwingReceiver
            .Setup(x => x.SubscribeAsync<DocumentPullBulk<TenantStreamDocument>>(
                $"Stream_{nameof(TenantStreamDocument)}",
                It.IsAny<CancellationToken>()))
            .ThrowsAsync(new InvalidOperationException("Simulated broker failure"));

        var expectedDoc = CreateDocument(["t1"]);
        var expectedBulk = new DocumentPullBulk<TenantStreamDocument>
        {
            Documents = [expectedDoc],
            Checkpoint = new Checkpoint
            {
                LastDocumentId = expectedDoc.Id,
                UpdatedAt = expectedDoc.UpdatedAt,
            },
        };
        var healthyReceiver = CreateReceiver(expectedBulk);

        // Act 1: pre-cancelled token fails before entering try and must not over-release the stream semaphore.
        using var cancelledCts = new CancellationTokenSource();
        await cancelledCts.CancelAsync();
        var cancelledAct = async () => await CollectAllAsync(
            resolver.DocumentChangedStream(healthyReceiver, ["t1"], context, cancelledCts.Token));
        await cancelledAct.Should().ThrowAsync<OperationCanceledException>();

        // Act 2: exception inside SubscribeAsync must release the stream semaphore in finally.
        var failingAct = async () => await CollectAllAsync(
            resolver.DocumentChangedStream(throwingReceiver.Object, ["t1"], context, CancellationToken.None));
        await failingAct.Should().ThrowAsync<InvalidOperationException>().WithMessage("Simulated broker failure");

        // Act 3: subsequent healthy subscription acquires and releases the lock cleanly without deadlock or SemaphoreFullException.
        using var timeoutCts = new CancellationTokenSource(TimeSpan.FromSeconds(2));
        var results = await CollectAllAsync(
            resolver.DocumentChangedStream(healthyReceiver, ["t1"], context, timeoutCts.Token));

        // Assert
        results.Should().HaveCount(1);
        results[0].Documents.Select(d => d.Id).Should().Equal(expectedDoc.Id);
    }

    private static TenantStreamDocument CreateDocument(List<string>? topics)
    {
        return new TenantStreamDocument
        {
            Id = Guid.NewGuid(),
            TenantId = "tenant-test",
            UpdatedAt = new DateTimeOffset(2026, 4, 20, 12, 0, 0, TimeSpan.Zero),
            IsDeleted = false,
            Topics = topics,
        };
    }

    private static ITopicEventReceiver CreateReceiver(params DocumentPullBulk<TenantStreamDocument>[] items)
    {
        var mockSourceStream = new Mock<ISourceStream<DocumentPullBulk<TenantStreamDocument>>>();
        mockSourceStream
            .Setup(x => x.ReadEventsAsync())
            .Returns(ToAsyncEnumerable(items));

        var mockReceiver = new Mock<ITopicEventReceiver>();
        mockReceiver
            .Setup(x => x.SubscribeAsync<DocumentPullBulk<TenantStreamDocument>>(
                $"Stream_{nameof(TenantStreamDocument)}",
                It.IsAny<CancellationToken>()))
            .ReturnsAsync(mockSourceStream.Object);

        return mockReceiver.Object;
    }

    private static async IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> ToAsyncEnumerable(
        DocumentPullBulk<TenantStreamDocument>[] items,
        [EnumeratorCancellation] CancellationToken cancellationToken = default)
    {
        await Task.Yield();
        foreach (var item in items)
        {
            cancellationToken.ThrowIfCancellationRequested();
            yield return item;
        }
    }

    private static async Task<List<DocumentPullBulk<TenantStreamDocument>>> CollectAllAsync(
        IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> stream)
    {
        var results = new List<DocumentPullBulk<TenantStreamDocument>>();
        await foreach (var item in stream)
        {
            results.Add(item);
        }

        return results;
    }

    private sealed class EmptyDocumentService : IDocumentService<TenantStreamDocument>
    {
        public IQueryable<TenantStreamDocument> GetQueryableDocuments() => Enumerable.Empty<TenantStreamDocument>().AsQueryable();

        public Task<List<TenantStreamDocument>> ExecuteQueryAsync(IQueryable<TenantStreamDocument> query, CancellationToken cancellationToken) =>
            Task.FromResult(query.ToList());

        public Task<TenantStreamDocument?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken) =>
            Task.FromResult<TenantStreamDocument?>(null);

        public Task<TenantStreamDocument> CreateDocumentAsync(TenantStreamDocument document, CancellationToken cancellationToken) =>
            Task.FromResult(document);

        public Task<TenantStreamDocument> UpdateDocumentAsync(TenantStreamDocument document, CancellationToken cancellationToken) =>
            Task.FromResult(document);

        public Task<TenantStreamDocument> MarkAsDeletedAsync(TenantStreamDocument document, CancellationToken cancellationToken) =>
            Task.FromResult(document);

        public bool AreDocumentsEqual(TenantStreamDocument document1, TenantStreamDocument document2) => document1.Id == document2.Id;

        public Task SaveChangesAsync(CancellationToken cancellationToken) => Task.CompletedTask;
    }

    private sealed class ReadinessSignalingReceiver(
        ITopicEventReceiver inner,
        SubscriptionReadinessTracker readiness) : ITopicEventReceiver
    {
        public async ValueTask<ISourceStream<TMessage>> SubscribeAsync<TMessage>(
            string topicName,
            CancellationToken cancellationToken = default)
        {
            var stream = await inner.SubscribeAsync<TMessage>(topicName, cancellationToken);
            readiness.SignalSubscribed();
            return stream;
        }

        public async ValueTask<ISourceStream<TMessage>> SubscribeAsync<TMessage>(
            string topicName,
            int? bufferCapacity,
            TopicBufferFullMode? bufferFullMode,
            CancellationToken cancellationToken = default)
        {
            var stream = await inner.SubscribeAsync<TMessage>(topicName, bufferCapacity, bufferFullMode, cancellationToken);
            readiness.SignalSubscribed();
            return stream;
        }
    }
}
