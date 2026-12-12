using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IdentityModel.Tokens.Jwt;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Claims;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading;
using System.Threading.Tasks;
using FluentAssertions;
using HotChocolate;
using HotChocolate.Execution;
using HotChocolate.Subscriptions;
using HotChocolate.Subscriptions.Diagnostics;
using LiveDocs.GraphQLApi.Security;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.IdentityModel.Tokens;
using RxDBDotNet.Extensions;
using RxDBDotNet.Models;
using RxDBDotNet.Services;
using RxDBDotNet.Tests.Setup;
using RxDBDotNet.Tests.Subscriptions;
using RxDBDotNet.Tests.Utils;
using StackExchange.Redis;

namespace RxDBDotNet.Tests;

[Collection("DockerSetup")]
public sealed class CustomSubscriptionResolverIntegrationTests : IAsyncLifetime
{
    private const string StreamTenantDocumentQuery = """
        subscription {
          streamTenantStreamDocument {
            documents {
              id
              tenantId
              topics
              updatedAt
              isDeleted
            }
            checkpoint {
              lastDocumentId
              updatedAt
            }
          }
        }
        """;

    private const string PushTenantDocumentMutation = """
        mutation PushTenantDoc($input: PushTenantStreamDocumentInput!) {
          pushTenantStreamDocument(input: $input) {
            tenantStreamDocument {
              id
            }
            errors {
              __typename
              ... on Error {
                message
              }
            }
          }
        }
        """;

    private TestContext? _testContext;

    public Task InitializeAsync()
    {
        return Task.CompletedTask;
    }

    public async Task DisposeAsync()
    {
        if (_testContext != null)
        {
            await _testContext.DisposeAsync();
        }
    }

    [Fact]
    public async Task ConcurrentSubscribers_SharingSameBroadcast_ShouldFilterAndProjectIndependentlyWithoutMutatingSharedBatch()
    {
        // Arrange: two concurrent subscribers with distinct claims/headers subscribe to the same stream
        // and receive the same shared DocumentPullBulk broadcast containing documents for both tenants.
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<TenantStreamDocument>, InMemoryTenantDocumentService>();
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<TenantStreamDocument, ProjectingTenantSubscriptionResolver>()
            .AddInMemorySubscriptions();
        var readiness = ReadinessSignalingTopicEventReceiver.Decorate(services, expectedSubscribers: 2);

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();
        var eventSender = provider.GetRequiredService<ITopicEventSender>();

        var requestA = CreateSubscriptionRequest("tenant-a", "view-alpha");
        var requestB = CreateSubscriptionRequest("tenant-b", "view-beta");

        var streamA = (await executor.ExecuteAsync(requestA)).ExpectResponseStream();
        var streamB = (await executor.ExecuteAsync(requestB)).ExpectResponseStream();

        var docA = new TenantStreamDocument
        {
            Id = Guid.NewGuid(),
            TenantId = "tenant-a",
            UpdatedAt = new DateTimeOffset(2026, 4, 16, 10, 0, 1, TimeSpan.Zero),
            IsDeleted = false,
            Topics = ["shared-origin"],
        };
        var docB = new TenantStreamDocument
        {
            Id = Guid.NewGuid(),
            TenantId = "tenant-b",
            UpdatedAt = new DateTimeOffset(2026, 4, 16, 10, 0, 2, TimeSpan.Zero),
            IsDeleted = false,
            Topics = ["shared-origin"],
        };

        var sharedBulk = new DocumentPullBulk<TenantStreamDocument>
        {
            Documents = [docA, docB],
            Checkpoint = new Checkpoint
            {
                LastDocumentId = docB.Id,
                UpdatedAt = docB.UpdatedAt,
            },
        };

        // Act: start both concurrent readers, then broadcast the single shared DocumentPullBulk instance.
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        await using var enumA = streamA.ReadResultsAsync().GetAsyncEnumerator(cts.Token);
        await using var enumB = streamB.ReadResultsAsync().GetAsyncEnumerator(cts.Token);

        var nextA = enumA.MoveNextAsync().AsTask();
        var nextB = enumB.MoveNextAsync().AsTask();

        await readiness.WaitAllSubscribedAsync(cts.Token);
        await eventSender.SendAsync($"Stream_{nameof(TenantStreamDocument)}", sharedBulk, cts.Token);

        (await nextA).Should().BeTrue();
        (await nextB).Should().BeTrue();

        // Assert: each subscriber receives only its own filtered & projected document, and the shared batch is untouched.
        using var jsonA = JsonDocument.Parse(enumA.Current.ToJson());
        using var jsonB = JsonDocument.Parse(enumB.Current.ToJson());

        jsonA.RootElement.TryGetProperty("errors", out _).Should().BeFalse(jsonA.RootElement.GetRawText());
        jsonB.RootElement.TryGetProperty("errors", out _).Should().BeFalse(jsonB.RootElement.GetRawText());

        var docsA = jsonA.RootElement.GetProperty("data").GetProperty("streamTenantStreamDocument").GetProperty("documents");
        docsA.GetArrayLength().Should().Be(1);
        docsA[0].GetProperty("id").GetGuid().Should().Be(docA.Id);
        docsA[0].GetProperty("tenantId").GetString().Should().Be("tenant-a");
        docsA[0].GetProperty("topics").EnumerateArray().Select(t => t.GetString()).Should().Equal("shared-origin", "projected:view-alpha");

        var docsB = jsonB.RootElement.GetProperty("data").GetProperty("streamTenantStreamDocument").GetProperty("documents");
        docsB.GetArrayLength().Should().Be(1);
        docsB[0].GetProperty("id").GetGuid().Should().Be(docB.Id);
        docsB[0].GetProperty("tenantId").GetString().Should().Be("tenant-b");
        docsB[0].GetProperty("topics").EnumerateArray().Select(t => t.GetString()).Should().Equal("shared-origin", "projected:view-beta");

        // Shared broadcast object and its document instances must remain unmutated.
        sharedBulk.Documents.Should().HaveCount(2);
        docA.Topics.Should().Equal("shared-origin");
        docB.Topics.Should().Equal("shared-origin");
    }

    [Fact]
    public async Task CustomSubscriptionResolver_WhenPerSubscriberFilterThrows_ShouldFailClosedWithoutDeliveringUnfilteredBatch()
    {
        // Arrange
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<TenantStreamDocument>, InMemoryTenantDocumentService>();
        services.AddGraphQLServer()
            .ModifyRequestOptions(o => o.IncludeExceptionDetails = true)
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<TenantStreamDocument, ThrowingFilterSubscriptionResolver>()
            .AddInMemorySubscriptions();
        var readiness = ReadinessSignalingTopicEventReceiver.Decorate(services, expectedSubscribers: 1);

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();
        var publisher = provider.GetRequiredService<IEventPublisher>();

        var request = CreateSubscriptionRequest("tenant-error", "fail-closed");
        var stream = (await executor.ExecuteAsync(request)).ExpectResponseStream();

        var sensitiveDoc = new TenantStreamDocument
        {
            Id = Guid.NewGuid(),
            TenantId = "tenant-confidential-secret",
            UpdatedAt = new DateTimeOffset(2026, 4, 16, 10, 5, 0, TimeSpan.Zero),
            IsDeleted = false,
            Topics = ["confidential-topic"],
        };

        // Act
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        await using var enumerator = stream.ReadResultsAsync().GetAsyncEnumerator(cts.Token);
        var nextTask = enumerator.MoveNextAsync().AsTask();

        await readiness.WaitAllSubscribedAsync(cts.Token);
        await publisher.PublishDocumentChangedEventAsync(sensitiveDoc, cts.Token);

        var observedError = false;
        var deliveredPayloads = new List<string>();
        try
        {
            if (await nextTask)
            {
                var rawPayload = enumerator.Current.ToJson();
                deliveredPayloads.Add(rawPayload);
                using var json = JsonDocument.Parse(rawPayload);
                if (json.RootElement.TryGetProperty("errors", out var errors) && errors.GetArrayLength() > 0)
                {
                    observedError = true;
                }
            }
        }
        catch (InvalidOperationException ex) when (ex.Message.Contains("Per-subscriber filter failed", StringComparison.Ordinal))
        {
            observedError = true;
        }

        // Assert: error propagated fail-closed and zero sensitive unfiltered batch data was ever delivered.
        observedError.Should().BeTrue("a throwing custom subscription resolver must fail closed with an error");
        foreach (var payload in deliveredPayloads)
        {
            payload.Should().NotContain(sensitiveDoc.Id.ToString("D"));
            payload.Should().NotContain("tenant-confidential-secret");
            payload.Should().NotContain("confidential-topic");
        }
    }

    [Fact]
    public async Task WebSocketSubscriptionOverRedis_WithCustomSubscriptionResolver_ShouldDeliverLiveMutationsOnlyToMatchingTenant()
    {
        // Arrange: full ASP.NET Core server over real Redis + WebSockets + JWT authentication
        // using AddReplicatedDocument<TenantStreamDocument, LiveRedisTenantSubscriptionResolver>().
        var readiness = new SubscriptionReadinessTracker(expectedSubscribers: 2);
        var redisReadiness = new RedisTopicReadinessListener();
        var store = new ConcurrentDictionary<Guid, TenantStreamDocument>();

        _testContext = new TestScenarioBuilder()
            .WithAuthorization()
            .ConfigureServices(services =>
            {
                services.AddSingleton(readiness);
                services.AddSingleton<ISubscriptionDiagnosticEventsListener>(redisReadiness);
                services.AddSingleton(store);
                services.AddScoped<IDocumentService<TenantStreamDocument>, PublishingTenantDocumentService>();
            })
            .ConfigureReplicatedDocument<TenantStreamDocument, LiveRedisTenantSubscriptionResolver>()
            .Build(TimeSpan.FromSeconds(30));

        var tokenTenantA = CreateTenantJwt("tenant-a");
        var tokenTenantB = CreateTenantJwt("tenant-b");

        await using var clientA = await _testContext.Factory.CreateGraphQLSubscriptionClientAsync(
            _testContext.CancellationToken,
            bearerToken: tokenTenantA);
        await using var clientB = await _testContext.Factory.CreateGraphQLSubscriptionClientAsync(
            _testContext.CancellationToken,
            bearerToken: tokenTenantB);

        var collectTaskA = CollectTenantEventsAsync(clientA, expectedCount: 2, TimeSpan.FromSeconds(15), _testContext.CancellationToken);
        var collectTaskB = CollectTenantEventsAsync(clientB, expectedCount: 1, TimeSpan.FromSeconds(15), _testContext.CancellationToken);

        await readiness.WaitAllSubscribedAsync(_testContext.CancellationToken);

        // HotChocolate's RedisTopic subscribes to Redis asynchronously on a background task after
        // SubscribeAsync returns an in-process ISourceStream. Wait for both the RedisTopic connection
        // diagnostic event and Redis itself (PUBSUB NUMSUB >= 1) before publishing mutations.
        var redisChannel = await redisReadiness.WaitConnectedAsync(_testContext.CancellationToken);
        var redisConnection = _testContext.Factory.Services.GetRequiredService<IConnectionMultiplexer>();
        await WaitForRedisChannelSubscriberAsync(redisConnection, redisChannel, _testContext.CancellationToken);

        var docA1Id = Guid.NewGuid();
        var docB1Id = Guid.NewGuid();
        var docA2Id = Guid.NewGuid();

        // Act: push live mutations for tenant-a and tenant-b over HTTP GraphQL.
        await PushTenantDocumentAsync(docA1Id, "tenant-a", tokenTenantA);
        await PushTenantDocumentAsync(docB1Id, "tenant-b", tokenTenantB);
        await PushTenantDocumentAsync(docA2Id, "tenant-a", tokenTenantA);

        var eventsA = await collectTaskA;
        var eventsB = await collectTaskB;

        // Assert: each WebSocket subscriber received ONLY live mutations belonging to its own tenant.
        eventsA.Select(e => e.Id).Should().Equal(docA1Id, docA2Id);
        eventsA.Should().OnlyContain(e => string.Equals(e.TenantId, "tenant-a", StringComparison.Ordinal));

        eventsB.Select(e => e.Id).Should().Equal(docB1Id);
        eventsB.Should().OnlyContain(e => string.Equals(e.TenantId, "tenant-b", StringComparison.Ordinal));
    }

    private static IQueryRequest CreateSubscriptionRequest(string tenantId, string viewTag)
    {
        var principal = new ClaimsPrincipal(
            new ClaimsIdentity([new Claim("tenant_id", tenantId)], authenticationType: "Test"));

        return QueryRequestBuilder.New()
            .SetQuery(StreamTenantDocumentQuery)
            .AddGlobalState(nameof(ClaimsPrincipal), principal)
            .AddGlobalState("ViewTag", viewTag)
            .Create();
    }

    private async Task PushTenantDocumentAsync(Guid id, string tenantId, string bearerToken)
    {
        var context = _testContext!;
        using var request = new HttpRequestMessage(HttpMethod.Post, "/graphql")
        {
            Content = JsonContent.Create(new
            {
                query = PushTenantDocumentMutation,
                variables = new
                {
                    input = new
                    {
                        tenantStreamDocumentPushRow = new[]
                        {
                            new
                            {
                                assumedMasterState = (object?)null,
                                newDocumentState = new
                                {
                                    id,
                                    tenantId,
                                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                                    isDeleted = false,
                                    topics = new[] { tenantId },
                                },
                            },
                        },
                    },
                },
            }),
        };
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", bearerToken);

        using var response = await context.HttpClient.SendAsync(request, context.CancellationToken);
        var body = await response.Content.ReadAsStringAsync(context.CancellationToken);
        response.IsSuccessStatusCode.Should().BeTrue($"GraphQL endpoint returned {(int)response.StatusCode}: {body}");

        using var json = JsonDocument.Parse(body);
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(body);
        json.RootElement.GetProperty("data").GetProperty("pushTenantStreamDocument").GetProperty("errors").ValueKind
            .Should().Be(JsonValueKind.Null, body);
    }

    private static async Task<List<(Guid Id, string TenantId)>> CollectTenantEventsAsync(
        GraphQLSubscriptionClient client,
        int expectedCount,
        TimeSpan timeout,
        CancellationToken cancellationToken)
    {
        var received = new List<(Guid Id, string TenantId)>();
        using var timeoutCts = new CancellationTokenSource(timeout);
        using var linkedCts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken, timeoutCts.Token);

        try
        {
            await foreach (var payload in client.SubscribeAndCollectAsync<JsonNode>(StreamTenantDocumentQuery, linkedCts.Token))
            {
                var docs = payload["data"]?["streamTenantStreamDocument"]?["documents"]?.AsArray();
                if (docs != null)
                {
                    foreach (var doc in docs)
                    {
                        if (doc != null)
                        {
                            received.Add((
                                Guid.Parse(doc["id"]!.GetValue<string>()),
                                doc["tenantId"]!.GetValue<string>()));
                        }
                    }
                }

                if (received.Count >= expectedCount)
                {
                    // Shorten the remaining collection window so any cross-tenant leak arriving
                    // right after expected events is still observed before terminating cleanly.
                    timeoutCts.CancelAfter(TimeSpan.FromMilliseconds(400));
                }
            }
        }
        catch (OperationCanceledException) when (linkedCts.IsCancellationRequested)
        {
            // Collection window elapsed cleanly.
        }

        return received;
    }

    private static string CreateTenantJwt(string tenantId)
    {
        var claims = new[]
        {
            new Claim(JwtRegisteredClaimNames.Sub, Guid.NewGuid().ToString("D")),
            new Claim(JwtRegisteredClaimNames.Jti, Guid.NewGuid().ToString("D")),
            new Claim("tenant_id", tenantId),
        };

        var key = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(JwtUtil.SecretKey));
        var credentials = new SigningCredentials(key, SecurityAlgorithms.HmacSha256);
        var token = new JwtSecurityToken(
            issuer: JwtUtil.Issuer,
            audience: JwtUtil.Audience,
            claims: claims,
            notBefore: DateTime.UtcNow.AddMinutes(-1),
            expires: DateTime.UtcNow.AddMinutes(30),
            signingCredentials: credentials);

        return new JwtSecurityTokenHandler().WriteToken(token);
    }

    private static async Task WaitForRedisChannelSubscriberAsync(
        IConnectionMultiplexer redisConnection,
        string redisChannel,
        CancellationToken cancellationToken)
    {
        var db = redisConnection.GetDatabase();

        while (true)
        {
            cancellationToken.ThrowIfCancellationRequested();

            var result = await db.ExecuteAsync("PUBSUB", "NUMSUB", redisChannel);
            var entries = (RedisResult[]?)result;
            if (entries is { Length: >= 2 } && (long)entries[1] >= 1)
            {
                return;
            }

            await Task.Delay(10, cancellationToken);
        }
    }

    private sealed class RedisTopicReadinessListener : SubscriptionDiagnosticEventsListener
    {
        private readonly TaskCompletionSource<string> _connectedChannel =
            new(TaskCreationOptions.RunContinuationsAsynchronously);

        public override void Connected(string topicName)
        {
            _connectedChannel.TrySetResult(topicName);
        }

        public Task<string> WaitConnectedAsync(CancellationToken cancellationToken)
        {
            return _connectedChannel.Task.WaitAsync(cancellationToken);
        }
    }

    private sealed class InMemoryTenantDocumentService : IDocumentService<TenantStreamDocument>
    {
        private readonly Dictionary<Guid, TenantStreamDocument> _documents = [];

        public IQueryable<TenantStreamDocument> GetQueryableDocuments() => _documents.Values.AsQueryable();

        public Task<List<TenantStreamDocument>> ExecuteQueryAsync(
            IQueryable<TenantStreamDocument> query,
            CancellationToken cancellationToken) => Task.FromResult(query.ToList());

        public Task<TenantStreamDocument?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken) =>
            Task.FromResult(_documents.GetValueOrDefault(id));

        public Task<TenantStreamDocument> CreateDocumentAsync(TenantStreamDocument document, CancellationToken cancellationToken)
        {
            _documents[document.Id] = document;
            return Task.FromResult(document);
        }

        public Task<TenantStreamDocument> UpdateDocumentAsync(TenantStreamDocument document, CancellationToken cancellationToken)
        {
            _documents[document.Id] = document;
            return Task.FromResult(document);
        }

        public Task<TenantStreamDocument> MarkAsDeletedAsync(TenantStreamDocument document, CancellationToken cancellationToken)
        {
            document.IsDeleted = true;
            _documents[document.Id] = document;
            return Task.FromResult(document);
        }

        public bool AreDocumentsEqual(TenantStreamDocument document1, TenantStreamDocument document2) =>
            document1.Id == document2.Id
            && string.Equals(document1.TenantId, document2.TenantId, StringComparison.Ordinal)
            && document1.UpdatedAt == document2.UpdatedAt
            && document1.IsDeleted == document2.IsDeleted;

        public Task SaveChangesAsync(CancellationToken cancellationToken) => Task.CompletedTask;
    }

    private sealed class PublishingTenantDocumentService(
        ConcurrentDictionary<Guid, TenantStreamDocument> store,
        IEventPublisher eventPublisher) : IDocumentService<TenantStreamDocument>
    {
        private readonly List<TenantStreamDocument> _pending = [];

        public IQueryable<TenantStreamDocument> GetQueryableDocuments() => store.Values.AsQueryable();

        public Task<List<TenantStreamDocument>> ExecuteQueryAsync(
            IQueryable<TenantStreamDocument> query,
            CancellationToken cancellationToken) => Task.FromResult(query.ToList());

        public Task<TenantStreamDocument?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken) =>
            Task.FromResult(store.GetValueOrDefault(id));

        public Task<TenantStreamDocument> CreateDocumentAsync(TenantStreamDocument document, CancellationToken cancellationToken)
        {
            store[document.Id] = document;
            _pending.Add(document);
            return Task.FromResult(document);
        }

        public Task<TenantStreamDocument> UpdateDocumentAsync(TenantStreamDocument document, CancellationToken cancellationToken)
        {
            store[document.Id] = document;
            _pending.Add(document);
            return Task.FromResult(document);
        }

        public Task<TenantStreamDocument> MarkAsDeletedAsync(TenantStreamDocument document, CancellationToken cancellationToken)
        {
            document.IsDeleted = true;
            store[document.Id] = document;
            _pending.Add(document);
            return Task.FromResult(document);
        }

        public bool AreDocumentsEqual(TenantStreamDocument document1, TenantStreamDocument document2) =>
            document1.Id == document2.Id
            && string.Equals(document1.TenantId, document2.TenantId, StringComparison.Ordinal)
            && document1.UpdatedAt == document2.UpdatedAt
            && document1.IsDeleted == document2.IsDeleted;

        public async Task SaveChangesAsync(CancellationToken cancellationToken)
        {
            foreach (var doc in _pending)
            {
                await eventPublisher.PublishDocumentChangedEventAsync(doc, cancellationToken);
            }

            _pending.Clear();
        }
    }
}
