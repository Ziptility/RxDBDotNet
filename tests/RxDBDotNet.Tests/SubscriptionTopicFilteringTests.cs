using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using FluentAssertions;
using HotChocolate;
using HotChocolate.Execution;
using HotChocolate.Subscriptions;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using RxDBDotNet.Extensions;
using RxDBDotNet.Models;
using RxDBDotNet.Services;
using RxDBDotNet.Tests.Subscriptions;

namespace RxDBDotNet.Tests;

public sealed class SubscriptionTopicFilteringTests
{
    private const string StreamTopicDocumentQuery = """
        subscription StreamTenantDocs($topics: [String!]) {
          streamTenantStreamDocument(topics: $topics) {
            documents {
              id
              topics
            }
            checkpoint {
              lastDocumentId
              updatedAt
            }
          }
        }
        """;

    [Fact]
    public async Task GraphQLSubscription_MixedTopicBulk_ShouldIsolateConcurrentSubscribersByTopicWithoutMutatingSharedBulk()
    {
        // Arrange
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<TenantStreamDocument>, EmptyDocumentService>();
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<TenantStreamDocument>()
            .AddInMemorySubscriptions();
        var readiness = ReadinessSignalingTopicEventReceiver.Decorate(services, expectedSubscribers: 2);

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();
        var eventSender = provider.GetRequiredService<ITopicEventSender>();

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

        var streamT1 = (await ExecuteStreamAsync(executor, ["t1"])).ExpectResponseStream();
        var streamT2 = (await ExecuteStreamAsync(executor, ["t2"])).ExpectResponseStream();

        // Act: start both concurrent readers, then broadcast a single mixed-topic DocumentPullBulk
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        await using var enumT1 = streamT1.ReadResultsAsync().GetAsyncEnumerator(cts.Token);
        await using var enumT2 = streamT2.ReadResultsAsync().GetAsyncEnumerator(cts.Token);

        var nextT1 = enumT1.MoveNextAsync().AsTask();
        var nextT2 = enumT2.MoveNextAsync().AsTask();

        await readiness.WaitAllSubscribedAsync(cts.Token);
        await eventSender.SendAsync($"Stream_{nameof(TenantStreamDocument)}", sharedBulk, cts.Token);

        (await nextT1).Should().BeTrue();
        (await nextT2).Should().BeTrue();

        // Assert: each subscriber receives only ordinal-matching documents and the exact checkpoint
        using var jsonT1 = JsonDocument.Parse(enumT1.Current.ToJson());
        using var jsonT2 = JsonDocument.Parse(enumT2.Current.ToJson());

        jsonT1.RootElement.TryGetProperty("errors", out _).Should().BeFalse(jsonT1.RootElement.GetRawText());
        jsonT2.RootElement.TryGetProperty("errors", out _).Should().BeFalse(jsonT2.RootElement.GetRawText());

        var payloadT1 = jsonT1.RootElement.GetProperty("data").GetProperty("streamTenantStreamDocument");
        payloadT1.GetProperty("documents").EnumerateArray().Select(d => d.GetProperty("id").GetGuid())
            .Should().Equal(docA.Id, docBoth.Id);
        payloadT1.GetProperty("checkpoint").GetProperty("lastDocumentId").GetGuid().Should().Be(checkpoint.LastDocumentId!.Value);

        var payloadT2 = jsonT2.RootElement.GetProperty("data").GetProperty("streamTenantStreamDocument");
        payloadT2.GetProperty("documents").EnumerateArray().Select(d => d.GetProperty("id").GetGuid())
            .Should().Equal(docB.Id, docBoth.Id);
        payloadT2.GetProperty("checkpoint").GetProperty("lastDocumentId").GetGuid().Should().Be(checkpoint.LastDocumentId!.Value);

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
    public async Task GraphQLSubscription_NonEmptyBulkWithNoMatchingTopics_ShouldSkipYielding()
    {
        // Arrange
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<TenantStreamDocument>, EmptyDocumentService>();
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<TenantStreamDocument>()
            .AddInMemorySubscriptions();
        var readiness = ReadinessSignalingTopicEventReceiver.Decorate(services, expectedSubscribers: 1);

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();
        var eventSender = provider.GetRequiredService<ITopicEventSender>();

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

        var stream = (await ExecuteStreamAsync(executor, ["t1"])).ExpectResponseStream();

        // Act
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        await using var enumerator = stream.ReadResultsAsync().GetAsyncEnumerator(cts.Token);
        var nextTask = enumerator.MoveNextAsync().AsTask();

        await readiness.WaitAllSubscribedAsync(cts.Token);
        await eventSender.SendAsync($"Stream_{nameof(TenantStreamDocument)}", unmatchedBulk, cts.Token);
        await eventSender.SendAsync($"Stream_{nameof(TenantStreamDocument)}", matchingBulk, cts.Token);

        (await nextTask).Should().BeTrue();

        // Assert: unmatched bulk was skipped and only matchingBulk was delivered
        using var json = JsonDocument.Parse(enumerator.Current.ToJson());
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());
        var payload = json.RootElement.GetProperty("data").GetProperty("streamTenantStreamDocument");
        payload.GetProperty("documents").EnumerateArray().Select(d => d.GetProperty("id").GetGuid())
            .Should().Equal(matchingDoc.Id);
        payload.GetProperty("checkpoint").GetProperty("lastDocumentId").GetGuid().Should().Be(matchingDoc.Id);
    }

    [Fact]
    public async Task GraphQLSubscription_EmptyBulk_ShouldStillYieldForCheckpointConsistency()
    {
        // Arrange
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<TenantStreamDocument>, EmptyDocumentService>();
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<TenantStreamDocument>()
            .AddInMemorySubscriptions();
        var readiness = ReadinessSignalingTopicEventReceiver.Decorate(services, expectedSubscribers: 1);

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();
        var eventSender = provider.GetRequiredService<ITopicEventSender>();

        var emptyBulk = new DocumentPullBulk<TenantStreamDocument>
        {
            Documents = [],
            Checkpoint = new Checkpoint
            {
                LastDocumentId = Guid.NewGuid(),
                UpdatedAt = new DateTimeOffset(2026, 4, 20, 12, 0, 2, TimeSpan.Zero),
            },
        };

        var stream = (await ExecuteStreamAsync(executor, ["t1"])).ExpectResponseStream();

        // Act
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        await using var enumerator = stream.ReadResultsAsync().GetAsyncEnumerator(cts.Token);
        var nextTask = enumerator.MoveNextAsync().AsTask();

        await readiness.WaitAllSubscribedAsync(cts.Token);
        await eventSender.SendAsync($"Stream_{nameof(TenantStreamDocument)}", emptyBulk, cts.Token);

        (await nextTask).Should().BeTrue();

        // Assert
        using var json = JsonDocument.Parse(enumerator.Current.ToJson());
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());
        var payload = json.RootElement.GetProperty("data").GetProperty("streamTenantStreamDocument");
        payload.GetProperty("documents").GetArrayLength().Should().Be(0);
        payload.GetProperty("checkpoint").GetProperty("lastDocumentId").GetGuid().Should().Be(emptyBulk.Checkpoint.LastDocumentId!.Value);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task GraphQLSubscription_NullOrEmptyTopics_ShouldYieldAllDocumentsUnchanged(bool useNullTopics)
    {
        // Arrange
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<TenantStreamDocument>, EmptyDocumentService>();
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<TenantStreamDocument>()
            .AddInMemorySubscriptions();
        var readiness = ReadinessSignalingTopicEventReceiver.Decorate(services, expectedSubscribers: 1);

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();
        var eventSender = provider.GetRequiredService<ITopicEventSender>();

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

        List<string>? topics = useNullTopics ? null : [];
        var stream = (await ExecuteStreamAsync(executor, topics)).ExpectResponseStream();

        // Act
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        await using var enumerator = stream.ReadResultsAsync().GetAsyncEnumerator(cts.Token);
        var nextTask = enumerator.MoveNextAsync().AsTask();

        await readiness.WaitAllSubscribedAsync(cts.Token);
        await eventSender.SendAsync($"Stream_{nameof(TenantStreamDocument)}", bulk, cts.Token);

        (await nextTask).Should().BeTrue();

        // Assert
        using var json = JsonDocument.Parse(enumerator.Current.ToJson());
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());
        var payload = json.RootElement.GetProperty("data").GetProperty("streamTenantStreamDocument");
        payload.GetProperty("documents").EnumerateArray().Select(d => d.GetProperty("id").GetGuid())
            .Should().Equal(docA.Id, docB.Id, docNone.Id);
    }

    [Fact]
    public async Task GraphQLSubscription_CustomResolverMutatingTopicsListAfterBaseCall_ShouldUseInitialSnapshot()
    {
        // Arrange: a custom SubscriptionResolver<T> registered via public AddReplicatedDocument<T, TCustom>()
        // mutates the topics list after calling base.DocumentChangedStream(...) and before enumeration starts.
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<TenantStreamDocument>, EmptyDocumentService>();
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<TenantStreamDocument, MutatingTopicsSubscriptionResolver>()
            .AddInMemorySubscriptions();
        var readiness = ReadinessSignalingTopicEventReceiver.Decorate(services, expectedSubscribers: 1);

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();
        var eventSender = provider.GetRequiredService<ITopicEventSender>();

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

        var stream = (await ExecuteStreamAsync(executor, ["t1"])).ExpectResponseStream();

        // Act
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        await using var enumerator = stream.ReadResultsAsync().GetAsyncEnumerator(cts.Token);
        var nextTask = enumerator.MoveNextAsync().AsTask();

        await readiness.WaitAllSubscribedAsync(cts.Token);
        await eventSender.SendAsync($"Stream_{nameof(TenantStreamDocument)}", bulk, cts.Token);

        (await nextTask).Should().BeTrue();

        // Assert: only "t1" from the initial snapshot matches; post-call mutation adding "t2" is ignored
        using var json = JsonDocument.Parse(enumerator.Current.ToJson());
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());
        var payload = json.RootElement.GetProperty("data").GetProperty("streamTenantStreamDocument");
        payload.GetProperty("documents").EnumerateArray().Select(d => d.GetProperty("id").GetGuid())
            .Should().Equal(docA.Id);
    }

    [Fact]
    public async Task GraphQLSubscription_ConcurrentSubscribersOnRealPubSub_ShouldDeliverEventToEverySubscriber()
    {
        // Arrange: regression test for HotChocolate 13.9.21 DefaultTopic<TMessage>.TrySubscribe()
        // taking EnterReadLock() around List<Channel<T>>.Add, which drops subscribers when multiple
        // clients subscribe concurrently to the same stream unless SubscriptionResolver serializes
        // underlying SubscribeAsync registration per stream.
        const int rounds = 20;
        const int concurrentSubscribers = 16;

        var readinessHolder = new MutableReadinessReceiverHolder();
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<TenantStreamDocument>, EmptyDocumentService>();
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<TenantStreamDocument>()
            .AddInMemorySubscriptions();
        readinessHolder.Decorate(services);

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();
        var eventSender = provider.GetRequiredService<ITopicEventSender>();

        var missedSubscribers = 0;

        for (var round = 0; round < rounds && missedSubscribers == 0; round++)
        {
            var readiness = new SubscriptionReadinessTracker(concurrentSubscribers);
            readinessHolder.SetTracker(readiness);
            var startGate = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            using var roundCts = new CancellationTokenSource(TimeSpan.FromSeconds(5));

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
                    try
                    {
                        var stream = (await ExecuteStreamAsync(executor, [subscribedTopic], roundCts.Token)).ExpectResponseStream();
                        await using var enumerator = stream.ReadResultsAsync().GetAsyncEnumerator(roundCts.Token);
                        if (!await enumerator.MoveNextAsync())
                        {
                            return (false, (Guid?)null);
                        }

                        using var json = JsonDocument.Parse(enumerator.Current.ToJson());
                        var docs = json.RootElement.GetProperty("data")
                            .GetProperty("streamTenantStreamDocument")
                            .GetProperty("documents");
                        return (docs.GetArrayLength() == 1, docs.GetArrayLength() == 1 ? docs[0].GetProperty("id").GetGuid() : (Guid?)null);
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
    public async Task GraphQLSubscription_WhenSubscribeFailsOrCancels_ShouldNotDeadlockOrCorruptSubsequentSubscribers()
    {
        // Arrange: configure a GraphQL server with a switchable ITopicEventReceiver so we exercise
        // pre-cancelled subscription, broker exception during SubscribeAsync, and subsequent healthy recovery
        // strictly through public GraphQL execution.
        var brokerController = new FaultInjectingTopicEventReceiverController();
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<TenantStreamDocument>, EmptyDocumentService>();
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<TenantStreamDocument>()
            .AddInMemorySubscriptions();
        brokerController.Decorate(services);

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();
        var eventSender = provider.GetRequiredService<ITopicEventSender>();

        // Act 1: pre-cancelled request fails before acquiring the stream semaphore and must not over-release it.
        using (var cancelledCts = new CancellationTokenSource())
        {
            await cancelledCts.CancelAsync();
            var cancelledStream = (await ExecuteStreamAsync(executor, ["t1"], cancelledCts.Token)).ExpectResponseStream();
            var cancelledItems = new List<IQueryResult>();
            await foreach (var item in cancelledStream.ReadResultsAsync().WithCancellation(cancelledCts.Token))
            {
                cancelledItems.Add(item);
            }

            cancelledItems.Should().BeEmpty();
        }

        // Act 2: broker exception inside SubscribeAsync must release the stream semaphore in finally.
        brokerController.ThrowOnNextSubscribe(new InvalidOperationException("Simulated broker failure"));
        var failingStream = (await ExecuteStreamAsync(executor, ["t1"])).ExpectResponseStream();
        Func<Task> failingAct = async () =>
        {
            await foreach (var _ in failingStream.ReadResultsAsync())
            {
            }
        };
        await failingAct.Should().ThrowAsync<InvalidOperationException>().WithMessage("Simulated broker failure");

        // Act 3: subsequent healthy subscription acquires and releases the lock cleanly without deadlock or SemaphoreFullException.
        var readiness = new SubscriptionReadinessTracker(1);
        brokerController.SetTracker(readiness);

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

        using var timeoutCts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        var healthyStream = (await ExecuteStreamAsync(executor, ["t1"], timeoutCts.Token)).ExpectResponseStream();
        await using var enumerator = healthyStream.ReadResultsAsync().GetAsyncEnumerator(timeoutCts.Token);
        var nextTask = enumerator.MoveNextAsync().AsTask();

        await readiness.WaitAllSubscribedAsync(timeoutCts.Token);
        await eventSender.SendAsync($"Stream_{nameof(TenantStreamDocument)}", expectedBulk, timeoutCts.Token);

        // Assert
        (await nextTask).Should().BeTrue();
        using var healthyJson = JsonDocument.Parse(enumerator.Current.ToJson());
        healthyJson.RootElement.TryGetProperty("errors", out _).Should().BeFalse(healthyJson.RootElement.GetRawText());
        healthyJson.RootElement.GetProperty("data")
            .GetProperty("streamTenantStreamDocument")
            .GetProperty("documents")
            .EnumerateArray()
            .Select(d => d.GetProperty("id").GetGuid())
            .Should().Equal(expectedDoc.Id);
    }

    private static Task<IExecutionResult> ExecuteStreamAsync(
        IRequestExecutor executor,
        List<string>? topics,
        CancellationToken cancellationToken = default)
    {
        var request = QueryRequestBuilder.New()
            .SetQuery(StreamTopicDocumentQuery)
            .SetVariableValues(new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["topics"] = topics,
            })
            .Create();

        return executor.ExecuteAsync(request, cancellationToken);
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

    private sealed class MutableReadinessReceiverHolder
    {
        private volatile SubscriptionReadinessTracker? _tracker;

        public void SetTracker(SubscriptionReadinessTracker tracker)
        {
            _tracker = tracker;
        }

        public void Decorate(IServiceCollection services)
        {
            var innerDescriptor = services.LastOrDefault(d => d.ServiceType == typeof(ITopicEventReceiver))
                ?? throw new InvalidOperationException("ITopicEventReceiver must be registered before decorating.");

            services.RemoveAll<ITopicEventReceiver>();
            services.Add(new ServiceDescriptor(
                typeof(ITopicEventReceiver),
                sp =>
                {
                    var inner = innerDescriptor.ImplementationInstance as ITopicEventReceiver
                        ?? (innerDescriptor.ImplementationFactory is not null
                            ? (ITopicEventReceiver)innerDescriptor.ImplementationFactory(sp)
                            : (ITopicEventReceiver)ActivatorUtilities.CreateInstance(sp, innerDescriptor.ImplementationType!));
                    return new DynamicTrackerTopicEventReceiver(inner, () => _tracker);
                },
                innerDescriptor.Lifetime));
        }

        private sealed class DynamicTrackerTopicEventReceiver(
            ITopicEventReceiver inner,
            Func<SubscriptionReadinessTracker?> getTracker) : ITopicEventReceiver
        {
            public async ValueTask<ISourceStream<TMessage>> SubscribeAsync<TMessage>(
                string topicName,
                CancellationToken cancellationToken = default)
            {
                var stream = await inner.SubscribeAsync<TMessage>(topicName, cancellationToken).ConfigureAwait(false);
                getTracker()?.SignalSubscribed();
                return stream;
            }

            public ValueTask<ISourceStream<TMessage>> SubscribeAsync<TMessage>(
                string topicName,
                int? bufferCapacity,
                TopicBufferFullMode? bufferFullMode,
                CancellationToken cancellationToken = default) =>
                inner.SubscribeAsync<TMessage>(topicName, bufferCapacity, bufferFullMode, cancellationToken);
        }
    }

    private sealed class FaultInjectingTopicEventReceiverController
    {
        private Exception? _nextException;
        private volatile SubscriptionReadinessTracker? _tracker;

        public void ThrowOnNextSubscribe(Exception exception)
        {
            Interlocked.Exchange(ref _nextException, exception);
        }

        public void SetTracker(SubscriptionReadinessTracker tracker)
        {
            _tracker = tracker;
        }

        public void Decorate(IServiceCollection services)
        {
            var innerDescriptor = services.LastOrDefault(d => d.ServiceType == typeof(ITopicEventReceiver))
                ?? throw new InvalidOperationException("ITopicEventReceiver must be registered before decorating.");

            services.RemoveAll<ITopicEventReceiver>();
            services.Add(new ServiceDescriptor(
                typeof(ITopicEventReceiver),
                sp =>
                {
                    var inner = innerDescriptor.ImplementationInstance as ITopicEventReceiver
                        ?? (innerDescriptor.ImplementationFactory is not null
                            ? (ITopicEventReceiver)innerDescriptor.ImplementationFactory(sp)
                            : (ITopicEventReceiver)ActivatorUtilities.CreateInstance(sp, innerDescriptor.ImplementationType!));
                    return new FaultInjectingReceiver(inner, this);
                },
                innerDescriptor.Lifetime));
        }

        private sealed class FaultInjectingReceiver(
            ITopicEventReceiver inner,
            FaultInjectingTopicEventReceiverController controller) : ITopicEventReceiver
        {
            public async ValueTask<ISourceStream<TMessage>> SubscribeAsync<TMessage>(
                string topicName,
                CancellationToken cancellationToken = default)
            {
                var ex = Interlocked.Exchange(ref controller._nextException, null);
                if (ex is not null)
                {
                    throw ex;
                }

                var stream = await inner.SubscribeAsync<TMessage>(topicName, cancellationToken).ConfigureAwait(false);
                controller._tracker?.SignalSubscribed();
                return stream;
            }

            public ValueTask<ISourceStream<TMessage>> SubscribeAsync<TMessage>(
                string topicName,
                int? bufferCapacity,
                TopicBufferFullMode? bufferFullMode,
                CancellationToken cancellationToken = default) =>
                inner.SubscribeAsync<TMessage>(topicName, bufferCapacity, bufferFullMode, cancellationToken);
        }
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
}
