using System;
using System.Collections.Generic;
using System.Linq;
using System.Security.Claims;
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
using RxDBDotNet.Documents;
using RxDBDotNet.Extensions;
using RxDBDotNet.Resolvers;
using RxDBDotNet.Services;
using RxDBDotNet.Tests.Subscriptions;

namespace RxDBDotNet.Tests;

public sealed class CustomSubscriptionResolverTests
{
    [Fact]
    public async Task AddReplicatedDocument_SingleTypeArg_ShouldUseDefaultSubscriptionResolver()
    {
        // Arrange: single-type-argument AddReplicatedDocument<TDocument>() stays source-compatible
        // and streams events through the default SubscriptionResolver<TDocument>.
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<DefaultStreamDoc>, EmptyDocService<DefaultStreamDoc>>();
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<DefaultStreamDoc>()
            .AddInMemorySubscriptions();
        var readiness = ReadinessSignalingTopicEventReceiver.Decorate(services, expectedSubscribers: 1);

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();
        var publisher = provider.GetRequiredService<IEventPublisher>();

        const string subscription = """
            subscription {
              streamDefaultStreamDoc {
                documents {
                  id
                }
                checkpoint {
                  lastDocumentId
                  updatedAt
                }
              }
            }
            """;

        var result = await executor.ExecuteAsync(subscription);
        var stream = result.ExpectResponseStream();

        var docId = Guid.NewGuid();
        var doc = new DefaultStreamDoc
        {
            Id = docId,
            TenantId = "tenant-a",
            UpdatedAt = new DateTimeOffset(2026, 4, 1, 10, 0, 0, TimeSpan.Zero).AddTicks(1234567),
            IsDeleted = false,
            Topics = ["tenant-a"],
        };

        // Act: start reading before publishing so the in-memory subscription is active.
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        await using var enumerator = stream.ReadResultsAsync().GetAsyncEnumerator(cts.Token);
        var nextTask = enumerator.MoveNextAsync().AsTask();

        await readiness.WaitAllSubscribedAsync(cts.Token);
        await publisher.PublishDocumentChangedEventAsync(doc, cts.Token);

        // Assert
        (await nextTask).Should().BeTrue();
        using var json = JsonDocument.Parse(enumerator.Current.ToJson());
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());

        var payload = json.RootElement.GetProperty("data").GetProperty("streamDefaultStreamDoc");
        payload.GetProperty("documents")[0].GetProperty("id").GetGuid().Should().Be(docId);
        payload.GetProperty("checkpoint").GetProperty("updatedAt").GetString().Should().Be("2026-04-01T10:00:00.1234567Z");
    }

    [Fact]
    public async Task AddReplicatedDocument_WithCustomSubscriptionResolver_ShouldInvokeOverrideWithResolverContext()
    {
        // Arrange: two-type-argument AddReplicatedDocument<TDocument, TSubscriptionResolver>() invokes
        // the custom resolver and passes the active IResolverContext (claims, global state, DI services).
        var tracker = new SubscriptionResolverInvocationTracker();
        var services = new ServiceCollection();
        services.AddSingleton(tracker);
        services.AddSingleton<IDocumentService<TenantStreamDocument>, EmptyDocService<TenantStreamDocument>>();
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<TenantStreamDocument, TenantScopedSubscriptionResolver>()
            .AddInMemorySubscriptions();
        var readiness = ReadinessSignalingTopicEventReceiver.Decorate(services, expectedSubscribers: 1);

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();
        var publisher = provider.GetRequiredService<IEventPublisher>();

        const string subscription = """
            subscription {
              streamTenantStreamDocument {
                documents {
                  id
                  tenantId
                }
                checkpoint {
                  lastDocumentId
                  updatedAt
                }
              }
            }
            """;

        var principal = new ClaimsPrincipal(
            new ClaimsIdentity([new Claim("tenant_id", "tenant-a")], authenticationType: "Test"));

        var request = QueryRequestBuilder.New()
            .SetQuery(subscription)
            .AddGlobalState(nameof(ClaimsPrincipal), principal)
            .AddGlobalState("CorrelationTag", "corr-123")
            .Create();

        var result = await executor.ExecuteAsync(request);
        var stream = result.ExpectResponseStream();

        var blockedDoc = new TenantStreamDocument
        {
            Id = Guid.NewGuid(),
            TenantId = "tenant-b",
            UpdatedAt = new DateTimeOffset(2026, 4, 1, 10, 0, 1, TimeSpan.Zero),
            IsDeleted = false,
            Topics = ["tenant-b"],
        };
        var allowedDoc = new TenantStreamDocument
        {
            Id = Guid.NewGuid(),
            TenantId = "tenant-a",
            UpdatedAt = new DateTimeOffset(2026, 4, 1, 10, 0, 2, TimeSpan.Zero),
            IsDeleted = false,
            Topics = ["tenant-a"],
        };

        // Act: publish an event for another tenant first (should be filtered out by custom resolver),
        // then publish an event for tenant-a (should be delivered).
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        await using var enumerator = stream.ReadResultsAsync().GetAsyncEnumerator(cts.Token);
        var nextTask = enumerator.MoveNextAsync().AsTask();

        await readiness.WaitAllSubscribedAsync(cts.Token);
        await publisher.PublishDocumentChangedEventAsync(blockedDoc, cts.Token);
        await publisher.PublishDocumentChangedEventAsync(allowedDoc, cts.Token);

        // Assert
        (await nextTask).Should().BeTrue();
        tracker.InvocationCount.Should().Be(1);
        tracker.ObservedTenantClaim.Should().Be("tenant-a");
        tracker.ObservedCorrelationTag.Should().Be("corr-123");

        using var json = JsonDocument.Parse(enumerator.Current.ToJson());
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());

        var docs = json.RootElement.GetProperty("data").GetProperty("streamTenantStreamDocument").GetProperty("documents");
        docs.GetArrayLength().Should().Be(1);
        docs[0].GetProperty("id").GetGuid().Should().Be(allowedDoc.Id);
        docs[0].GetProperty("tenantId").GetString().Should().Be("tenant-a");
    }

    [Fact]
    public async Task AddReplicatedDocument_WithDefaultAndCustomResolversOnSameSchema_ShouldIsolateEachDocument()
    {
        // Arrange: register one document with 1-type-arg default resolver and another with 2-type-arg custom resolver.
        var tracker = new SubscriptionResolverInvocationTracker();
        var services = new ServiceCollection();
        services.AddSingleton(tracker);
        services.AddSingleton<IDocumentService<DefaultStreamDoc>, EmptyDocService<DefaultStreamDoc>>();
        services.AddSingleton<IDocumentService<TenantStreamDocument>, EmptyDocService<TenantStreamDocument>>();
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<DefaultStreamDoc>()
            .AddReplicatedDocument<TenantStreamDocument, TenantScopedSubscriptionResolver>()
            .AddInMemorySubscriptions();
        var readiness = ReadinessSignalingTopicEventReceiver.Decorate(services, expectedSubscribers: 1);

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();
        var publisher = provider.GetRequiredService<IEventPublisher>();

        // Act: subscribe to the default-resolver document and confirm the custom resolver is not invoked.
        var defaultResult = await executor.ExecuteAsync("subscription { streamDefaultStreamDoc { documents { id } } }");
        var defaultStream = defaultResult.ExpectResponseStream();

        var docId = Guid.NewGuid();
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        await using var enumerator = defaultStream.ReadResultsAsync().GetAsyncEnumerator(cts.Token);
        var nextTask = enumerator.MoveNextAsync().AsTask();

        await readiness.WaitAllSubscribedAsync(cts.Token);
        await publisher.PublishDocumentChangedEventAsync(
            new DefaultStreamDoc
            {
                Id = docId,
                TenantId = "tenant-b",
                UpdatedAt = DateTimeOffset.UtcNow,
                IsDeleted = false,
            },
            cts.Token);

        // Assert
        (await nextTask).Should().BeTrue();
        tracker.InvocationCount.Should().Be(0, "subscribing to the default-resolver document must not invoke another document's custom resolver");
        using var json = JsonDocument.Parse(enumerator.Current.ToJson());
        json.RootElement.GetProperty("data").GetProperty("streamDefaultStreamDoc").GetProperty("documents")[0]
            .GetProperty("id").GetGuid().Should().Be(docId);
    }

    [Fact]
    public void SubscriptionResolver_DocumentChangedStream_ShouldThrowOnNullEventReceiverOrContext()
    {
        var resolver = new SubscriptionResolver<DefaultStreamDoc>();
        var receiver = new Mock<ITopicEventReceiver>().Object;
        var context = new Mock<IResolverContext>().Object;

        var nullReceiverAct = () => resolver.DocumentChangedStream(null!, null, context, CancellationToken.None);
        var nullContextAct = () => resolver.DocumentChangedStream(receiver, null, null!, CancellationToken.None);

        nullReceiverAct.Should().Throw<ArgumentNullException>().WithParameterName("eventReceiver");
        nullContextAct.Should().Throw<ArgumentNullException>().WithParameterName("context");
    }

    [GraphQLName("DefaultStreamDoc")]
    private sealed class DefaultStreamDoc : IReplicatedDocument
    {
        public required Guid Id { get; init; }

        public required string TenantId { get; init; }

        public required DateTimeOffset UpdatedAt { get; set; }

        public required bool IsDeleted { get; set; }

        public List<string>? Topics { get; init; }
    }

    private sealed class EmptyDocService<TDocument> : IDocumentService<TDocument>
        where TDocument : class, IReplicatedDocument
    {
        public IQueryable<TDocument> GetQueryableDocuments() => Enumerable.Empty<TDocument>().AsQueryable();

        public Task<List<TDocument>> ExecuteQueryAsync(IQueryable<TDocument> query, CancellationToken cancellationToken) =>
            Task.FromResult(query.ToList());

        public Task<TDocument?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken) =>
            Task.FromResult<TDocument?>(null);

        public Task<TDocument> CreateDocumentAsync(TDocument document, CancellationToken cancellationToken) =>
            Task.FromResult(document);

        public Task<TDocument> UpdateDocumentAsync(TDocument document, CancellationToken cancellationToken) =>
            Task.FromResult(document);

        public Task<TDocument> MarkAsDeletedAsync(TDocument document, CancellationToken cancellationToken) =>
            Task.FromResult(document);

        public bool AreDocumentsEqual(TDocument document1, TDocument document2) => document1.Id == document2.Id;

        public Task SaveChangesAsync(CancellationToken cancellationToken) => Task.CompletedTask;
    }
}
