using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using FluentAssertions;
using HotChocolate;
using HotChocolate.Execution;
using HotChocolate.Types;
using Microsoft.Extensions.DependencyInjection;
using RxDBDotNet.Documents;
using RxDBDotNet.Extensions;
using RxDBDotNet.Services;
using RxDBDotNet.Types;

namespace RxDBDotNet.Tests;

public sealed class CheckpointDateTimeTypeTests
{
    private const string PullScalarDocsQuery = """
        query PullScalarDocs($checkpoint: ScalarCheckpointDocInputCheckpoint, $limit: Int!) {
          pullScalarCheckpointDoc(checkpoint: $checkpoint, limit: $limit) {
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

    [Fact]
    public async Task SchemaIntrospection_ShouldExposeReplicationCheckpointDateTimeScalarMetadata()
    {
        // Arrange
        var executor = await BuildExecutorAsync([]);

        const string introspectionQuery = """
            query {
              __type(name: "ReplicationCheckpointDateTime") {
                kind
                name
                specifiedByURL
              }
            }
            """;

        // Act
        var result = await executor.ExecuteAsync(introspectionQuery);
        using var json = JsonDocument.Parse(result.ToJson());

        // Assert
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());
        var scalarType = json.RootElement.GetProperty("data").GetProperty("__type");
        scalarType.GetProperty("kind").GetString().Should().Be("SCALAR");
        scalarType.GetProperty("name").GetString().Should().Be("ReplicationCheckpointDateTime");
        scalarType.GetProperty("specifiedByURL").ValueKind.Should().Be(
            JsonValueKind.Null,
            "the built-in DateTime specification mandates three fractional digits");
    }

    [Fact]
    public async Task PullCheckpoint_ShouldPreserveSevenDigitsForUtcTimestamp()
    {
        var timestamp = new DateTimeOffset(2026, 3, 31, 12, 2, 1, TimeSpan.Zero).AddTicks(4_900_045);
        var doc = CreateDocument(timestamp);
        var executor = await BuildExecutorAsync([doc]);

        var page = await PullAsync(executor, checkpoint: null, limit: 10);

        page.DocumentIds.Should().Equal(doc.Id);
        page.UpdatedAtRaw.Should().Be("2026-03-31T12:02:01.4900045Z");
    }

    [Fact]
    public async Task PullCheckpoint_ShouldAlwaysEmitSevenDigitsEvenWhenSubSecondIsZero()
    {
        var timestamp = new DateTimeOffset(2026, 3, 31, 12, 2, 1, TimeSpan.Zero);
        var doc = CreateDocument(timestamp);
        var executor = await BuildExecutorAsync([doc]);

        var page = await PullAsync(executor, checkpoint: null, limit: 10);

        page.DocumentIds.Should().Equal(doc.Id);
        page.UpdatedAtRaw.Should().Be("2026-03-31T12:02:01.0000000Z");
    }

    [Theory]
    [InlineData(-5, 0, "2026-03-31T12:02:01.4900045-05:00")]
    [InlineData(5, 30, "2026-03-31T12:02:01.4900045+05:30")]
    public async Task PullCheckpoint_ShouldPreserveSevenDigitsAndNonUtcOffset(int offsetHours, int offsetMinutes, string expected)
    {
        var offset = new TimeSpan(offsetHours, offsetMinutes, 0);
        var timestamp = new DateTimeOffset(2026, 3, 31, 12, 2, 1, offset).AddTicks(4_900_045);
        var doc = CreateDocument(timestamp);
        var executor = await BuildExecutorAsync([doc]);

        var page = await PullAsync(executor, checkpoint: null, limit: 10);

        page.DocumentIds.Should().Equal(doc.Id);
        page.UpdatedAtRaw.Should().Be(expected);
    }

    [Fact]
    public async Task PullCheckpoint_WithEmptyStoreAndEchoedNullFieldCheckpoint_ShouldSerializeNullAndResumeCleanly()
    {
        var store = new MutableScalarDocStore();
        var executor = await BuildExecutorAsync(store);

        // Initial pull on empty store emits null checkpoint fields.
        var initialEmpty = await PullAsync(executor, checkpoint: null, limit: 10);
        initialEmpty.DocumentIds.Should().BeEmpty();
        initialEmpty.LastDocumentIdRaw.Should().BeNull();
        initialEmpty.UpdatedAtRaw.Should().BeNull();

        // Echoing the non-null checkpoint object with null fields after a document arrives resumes cleanly.
        var doc = CreateDocument(new DateTimeOffset(2026, 3, 31, 12, 2, 1, TimeSpan.Zero).AddTicks(4_900_045));
        store.Add(doc);

        var resumed = await PullAsync(
            executor,
            new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["lastDocumentId"] = null,
                ["updatedAt"] = null,
            },
            limit: 10);

        resumed.DocumentIds.Should().Equal(doc.Id);
        resumed.UpdatedAtRaw.Should().Be("2026-03-31T12:02:01.4900045Z");
    }

    [Theory]
    [InlineData(0, "2026-03-31T12:02:01.4900045Z")]
    [InlineData(-5, "2026-03-31T12:02:01.4900045-05:00")]
    public async Task PullCheckpoint_WithClrDateTimeOffsetVariable_ShouldPreserveSevenDigitPrecision(int offsetHours, string expectedSerialized)
    {
        // Passing a CLR DateTimeOffset in GraphQL variables exercises scalar ParseResult -> ParseValue(DateTimeOffset)
        // through Hot Chocolate's public execution pipeline.
        var checkpointTime = new DateTimeOffset(2026, 3, 31, 12, 2, 1, TimeSpan.FromHours(offsetHours)).AddTicks(4_900_045);
        var docAtCheckpoint = CreateDocument(checkpointTime);
        var docOneTickLater = CreateDocument(checkpointTime.AddTicks(1));
        var executor = await BuildExecutorAsync([docAtCheckpoint, docOneTickLater]);

        var afterPage = await PullAsync(
            executor,
            new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["lastDocumentId"] = docAtCheckpoint.Id.ToString("D"),
                ["updatedAt"] = checkpointTime,
            },
            limit: 10);

        afterPage.DocumentIds.Should().Equal(docOneTickLater.Id);

        // Empty pull echoes the CLR DateTimeOffset variable formatted with 7 fractional digits.
        var emptyExecutor = await BuildExecutorAsync([]);
        var echoedEmpty = await PullAsync(
            emptyExecutor,
            new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["lastDocumentId"] = docAtCheckpoint.Id.ToString("D"),
                ["updatedAt"] = checkpointTime,
            },
            limit: 10);

        echoedEmpty.DocumentIds.Should().BeEmpty();
        echoedEmpty.UpdatedAtRaw.Should().Be(expectedSerialized);
    }

    [Theory]
    [InlineData("2026-03-31T12:02:01.490Z", "2026-03-31T12:02:01.4900000Z")]
    [InlineData("2026-03-31T12:02:01.4900045Z", "2026-03-31T12:02:01.4900045Z")]
    [InlineData("2026-03-31T12:02:01.490-05:00", "2026-03-31T12:02:01.4900000-05:00")]
    [InlineData("2026-03-31T12:02:01.4900045-05:00", "2026-03-31T12:02:01.4900045-05:00")]
    [InlineData("2026-03-31T12:02:01Z", "2026-03-31T12:02:01.0000000Z")]
    public async Task PullCheckpoint_WithVariableString_ShouldAcceptLegacyAndFullPrecisionCheckpoints(string inputTimestamp, string expectedEcho)
    {
        var executor = await BuildExecutorAsync([]);
        var checkpointId = Guid.NewGuid();

        var page = await PullAsync(
            executor,
            new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["lastDocumentId"] = checkpointId.ToString("D"),
                ["updatedAt"] = inputTimestamp,
            },
            limit: 10);

        page.DocumentIds.Should().BeEmpty();
        page.UpdatedAtRaw.Should().Be(expectedEcho);
        DateTimeOffset.Parse(page.UpdatedAtRaw!, CultureInfo.InvariantCulture)
            .Should().BeExactly(DateTimeOffset.Parse(inputTimestamp, CultureInfo.InvariantCulture));
    }

    [Theory]
    [InlineData("2026-03-31T12:02:01.490Z", "2026-03-31T12:02:01.4900000Z")]
    [InlineData("2026-03-31T12:02:01.4900045Z", "2026-03-31T12:02:01.4900045Z")]
    [InlineData("2026-03-31T12:02:01.4900045-05:00", "2026-03-31T12:02:01.4900045-05:00")]
    public async Task PullCheckpoint_WithInlineLiteral_ShouldPreserveTicksForLegacyAndSevenDigitLiterals(string literal, string expectedEcho)
    {
        var executor = await BuildExecutorAsync([]);
        var checkpointId = Guid.NewGuid();
        var query = $$"""
            query {
              pullScalarCheckpointDoc(
                checkpoint: { lastDocumentId: "{{checkpointId:D}}", updatedAt: "{{literal}}" }
                limit: 10
              ) {
                documents { id }
                checkpoint { lastDocumentId updatedAt }
              }
            }
            """;

        var result = await executor.ExecuteAsync(query);
        using var json = JsonDocument.Parse(result.ToJson());

        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());
        var updatedAt = json.RootElement.GetProperty("data")
            .GetProperty("pullScalarCheckpointDoc")
            .GetProperty("checkpoint")
            .GetProperty("updatedAt")
            .GetString();

        updatedAt.Should().Be(expectedEcho);
        DateTimeOffset.Parse(updatedAt!, CultureInfo.InvariantCulture)
            .Should().BeExactly(DateTimeOffset.Parse(literal, CultureInfo.InvariantCulture));
    }

    [Theory]
    [InlineData("not-a-timestamp")]
    [InlineData(42)]
    public async Task PullCheckpoint_WithInvalidVariableInput_ShouldFailClosedWithGraphQLError(object invalidUpdatedAt)
    {
        var executor = await BuildExecutorAsync([]);
        var request = QueryRequestBuilder.New()
            .SetQuery(PullScalarDocsQuery)
            .SetVariableValues(new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["checkpoint"] = new Dictionary<string, object?>(StringComparer.Ordinal)
                {
                    ["lastDocumentId"] = Guid.NewGuid().ToString("D"),
                    ["updatedAt"] = invalidUpdatedAt,
                },
                ["limit"] = 10,
            })
            .Create();

        var result = await executor.ExecuteAsync(request);
        using var json = JsonDocument.Parse(result.ToJson());

        json.RootElement.TryGetProperty("errors", out var errors).Should().BeTrue(json.RootElement.GetRawText());
        errors.GetArrayLength().Should().BeGreaterThan(0);
    }

    [Fact]
    public async Task GraphQLField_WithDateTimeAndNullRuntimeValues_ShouldSerializeSevenDigitUtcAndNull()
    {
        var executor = await BuildExecutorAsync([]);
        var utcDateTime = new DateTime(2026, 3, 31, 12, 2, 1, DateTimeKind.Utc).AddTicks(4_900_045);
        var localDateTime = utcDateTime.ToLocalTime();

        const string query = """
            query {
              typedUtcDateTimeField
              typedLocalDateTimeField
              nullRuntimeValueField
            }
            """;

        var result = await executor.ExecuteAsync(query);
        using var json = JsonDocument.Parse(result.ToJson());

        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());
        var data = json.RootElement.GetProperty("data");
        data.GetProperty("typedUtcDateTimeField").GetString().Should().Be("2026-03-31T12:02:01.4900045Z");

        var localFieldRaw = data.GetProperty("typedLocalDateTimeField").GetString();
        localFieldRaw.Should().NotBeNull();
        localFieldRaw.Should().Contain(".4900045");
        DateTimeOffset.Parse(localFieldRaw!, CultureInfo.InvariantCulture)
            .UtcTicks.Should().Be(new DateTimeOffset(utcDateTime, TimeSpan.Zero).UtcTicks);

        data.GetProperty("nullRuntimeValueField").ValueKind.Should().Be(JsonValueKind.Null);

        var scalar = executor.Schema.GetType<ScalarType>("ReplicationCheckpointDateTime");
        scalar.TrySerialize(utcDateTime, out var utcSerialized).Should().BeTrue();
        utcSerialized.Should().Be("2026-03-31T12:02:01.4900045Z");
        scalar.TrySerialize(localDateTime, out var localSerialized).Should().BeTrue();
        localSerialized.Should().Be("2026-03-31T12:02:01.4900045Z");
        scalar.TrySerialize(null, out var nullSerialized).Should().BeTrue();
        nullSerialized.Should().BeNull();
        scalar.Serialize(null).Should().BeNull();
    }

    [Fact]
    public async Task GraphQLField_WithInvalidRuntimeValue_ShouldFailWithSerializationException()
    {
        var executor = await BuildExecutorAsync([]);

        const string query = """
            query {
              invalidRuntimeValueField
            }
            """;

        var result = await executor.ExecuteAsync(query);
        var queryResult = result.ExpectQueryResult();
        var error = queryResult.Errors.Should().ContainSingle().Subject;
        error.Message.Should().Contain("ReplicationCheckpointDateTime");
        error.Exception.Should().BeNull();

        using var json = JsonDocument.Parse(result.ToJson());
        json.RootElement.TryGetProperty("errors", out var errors).Should().BeTrue(json.RootElement.GetRawText());
        errors.GetArrayLength().Should().Be(1);

        var scalar = executor.Schema.GetType<ScalarType>("ReplicationCheckpointDateTime");
        scalar.TrySerialize(42, out var invalidSerialized).Should().BeFalse();
        invalidSerialized.Should().BeNull();
        var act = () => scalar.Serialize(42);
        act.Should().Throw<SerializationException>();
    }

    private static ScalarCheckpointDoc CreateDocument(DateTimeOffset updatedAt) =>
        new()
        {
            Id = Guid.NewGuid(),
            UpdatedAt = updatedAt,
            IsDeleted = false,
            Topics = [],
        };

    private static Task<IRequestExecutor> BuildExecutorAsync(IEnumerable<ScalarCheckpointDoc> seed)
    {
        var store = new MutableScalarDocStore();
        foreach (var doc in seed)
        {
            store.Add(doc);
        }

        return BuildExecutorAsync(store);
    }

    private static async Task<IRequestExecutor> BuildExecutorAsync(MutableScalarDocStore store)
    {
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<ScalarCheckpointDoc>>(new ScalarDocService(store));
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<ScalarCheckpointDoc>()
            .AddTypeExtension<ScalarContractQueryExtension>()
            .AddInMemorySubscriptions();

        return await services.BuildServiceProvider().GetRequestExecutorAsync();
    }

    private static async Task<PullPage> PullAsync(
        IRequestExecutor executor,
        Dictionary<string, object?>? checkpoint,
        int limit)
    {
        var request = QueryRequestBuilder.New()
            .SetQuery(PullScalarDocsQuery)
            .SetVariableValues(new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["checkpoint"] = checkpoint,
                ["limit"] = limit,
            })
            .Create();

        var result = await executor.ExecuteAsync(request);
        using var json = JsonDocument.Parse(result.ToJson());
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());

        var pull = json.RootElement.GetProperty("data").GetProperty("pullScalarCheckpointDoc");
        var ids = pull.GetProperty("documents")
            .EnumerateArray()
            .Select(d => d.GetProperty("id").GetGuid())
            .ToList();
        var cp = pull.GetProperty("checkpoint");
        return new PullPage(
            ids,
            cp.GetProperty("lastDocumentId").GetString(),
            cp.GetProperty("updatedAt").GetString());
    }

    private sealed class ScalarContractQueryExtension : ObjectTypeExtension
    {
        protected override void Configure(IObjectTypeDescriptor descriptor)
        {
            descriptor.Name(OperationTypeNames.Query);

            descriptor.Field("typedUtcDateTimeField")
                .Type<CheckpointDateTimeType>()
                .Resolve(_ => new DateTime(2026, 3, 31, 12, 2, 1, DateTimeKind.Utc).AddTicks(4_900_045));

            descriptor.Field("typedLocalDateTimeField")
                .Type<CheckpointDateTimeType>()
                .Resolve(_ => new DateTime(2026, 3, 31, 12, 2, 1, DateTimeKind.Utc).AddTicks(4_900_045).ToLocalTime());

            descriptor.Field("nullRuntimeValueField")
                .Type<CheckpointDateTimeType>()
                .Resolve(_ => (object?)null);

            descriptor.Field("invalidRuntimeValueField")
                .Type<CheckpointDateTimeType>()
                .Resolve(_ => (object)42);
        }
    }

    private sealed record PullPage(
        IReadOnlyList<Guid> DocumentIds,
        string? LastDocumentIdRaw,
        string? UpdatedAtRaw);

    [GraphQLName("ScalarCheckpointDoc")]
    private sealed class ScalarCheckpointDoc : IReplicatedDocument
    {
        public required Guid Id { get; init; }

        public required DateTimeOffset UpdatedAt { get; set; }

        public required bool IsDeleted { get; set; }

        public List<string>? Topics { get; init; }
    }

    private sealed class MutableScalarDocStore
    {
        private readonly Dictionary<Guid, ScalarCheckpointDoc> _docs = [];

        public void Add(ScalarCheckpointDoc doc) => _docs[doc.Id] = doc;

        public IQueryable<ScalarCheckpointDoc> Queryable() => _docs.Values.AsQueryable();

        public ScalarCheckpointDoc? GetById(Guid id) => _docs.GetValueOrDefault(id);
    }

    private sealed class ScalarDocService(MutableScalarDocStore store) : IDocumentService<ScalarCheckpointDoc>
    {
        public IQueryable<ScalarCheckpointDoc> GetQueryableDocuments() => store.Queryable();

        public Task<List<ScalarCheckpointDoc>> ExecuteQueryAsync(IQueryable<ScalarCheckpointDoc> query, CancellationToken cancellationToken) =>
            Task.FromResult(query.ToList());

        public Task<ScalarCheckpointDoc?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken) =>
            Task.FromResult(store.GetById(id));

        public Task<ScalarCheckpointDoc> CreateDocumentAsync(ScalarCheckpointDoc document, CancellationToken cancellationToken)
        {
            store.Add(document);
            return Task.FromResult(document);
        }

        public Task<ScalarCheckpointDoc> UpdateDocumentAsync(ScalarCheckpointDoc document, CancellationToken cancellationToken)
        {
            store.Add(document);
            return Task.FromResult(document);
        }

        public Task<ScalarCheckpointDoc> MarkAsDeletedAsync(ScalarCheckpointDoc document, CancellationToken cancellationToken)
        {
            document.IsDeleted = true;
            store.Add(document);
            return Task.FromResult(document);
        }

        public bool AreDocumentsEqual(ScalarCheckpointDoc document1, ScalarCheckpointDoc document2) =>
            document1.Id == document2.Id && document1.UpdatedAt == document2.UpdatedAt && document1.IsDeleted == document2.IsDeleted;

        public Task SaveChangesAsync(CancellationToken cancellationToken) => Task.CompletedTask;
    }
}
