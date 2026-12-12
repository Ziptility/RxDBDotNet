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
using Microsoft.Extensions.DependencyInjection;
using RxDBDotNet.Documents;
using RxDBDotNet.Extensions;
using RxDBDotNet.Services;

namespace RxDBDotNet.Tests;

public sealed class CheckpointPrecisionExecutionTests
{
    private static readonly DateTimeOffset ClusterTimestamp =
        new DateTimeOffset(2026, 3, 31, 12, 2, 1, TimeSpan.Zero).AddTicks(4_900_045);

    [Fact]
    public async Task Schema_ShouldUseReplicationCheckpointDateTimeOnlyForCheckpointFields()
    {
        // Arrange
        var executor = await BuildExecutorAsync(new InMemoryPreciseItemService([]));

        const string query = """
            query CheckpointTimestampScalarScope {
              checkpoint: __type(name: "Checkpoint") {
                fields {
                  name
                  type { name ofType { name } }
                }
              }
              checkpointInput: __type(name: "PreciseItemInputCheckpoint") {
                inputFields {
                  name
                  type { name ofType { name } }
                }
              }
              document: __type(name: "PreciseItem") {
                fields {
                  name
                  type { name ofType { name } }
                }
              }
            }
            """;

        // Act
        var result = await executor.ExecuteAsync(query);
        using var json = JsonDocument.Parse(result.ToJson());

        // Assert
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());
        var data = json.RootElement.GetProperty("data");

        GetFieldTypeName(data.GetProperty("checkpoint"), "fields", "updatedAt").Should()
            .Be("ReplicationCheckpointDateTime");
        GetFieldTypeName(data.GetProperty("checkpointInput"), "inputFields", "updatedAt").Should()
            .Be("ReplicationCheckpointDateTime");
        GetFieldTypeName(data.GetProperty("document"), "fields", "updatedAt").Should()
            .Be("DateTime", "document UpdatedAt fields should retain the built-in DateTime scalar");
    }

    [Fact]
    public async Task PullCheckpoint_WithEqualSubMillisecondTimestampCluster_ShouldAdvanceAndTerminate()
    {
        // Arrange: three documents sharing the exact same 7-digit sub-millisecond timestamp.
        var expectedIds = Enumerable.Range(1, 3).Select(_ => Guid.NewGuid()).ToArray();
        var docs = expectedIds.Select(id => new PreciseItem
        {
            Id = id,
            UpdatedAt = ClusterTimestamp,
            IsDeleted = false,
            Topics = [],
        });

        var executor = await BuildExecutorAsync(new InMemoryPreciseItemService(docs));

        // Act: echo each server checkpoint verbatim across batch-size-2 pulls.
        var seenIds = new HashSet<Guid>();
        Dictionary<string, object?>? checkpoint = null;
        string? firstUpdatedAt = null;
        var terminated = false;

        for (var iteration = 0; iteration < expectedIds.Length + 2; iteration++)
        {
            var pull = await PullAsync(executor, checkpoint, limit: 2);
            firstUpdatedAt ??= pull.UpdatedAt;

            foreach (var id in pull.DocumentIds)
            {
                seenIds.Add(id).Should().BeTrue($"document {id} should be returned at most once");
            }

            checkpoint = pull.ToVariableDictionary();
            if (pull.DocumentIds.Count < 2)
            {
                terminated = true;
                break;
            }
        }

        // Assert
        terminated.Should().BeTrue("pagination must terminate without repeating documents");
        seenIds.Should().BeEquivalentTo(expectedIds);
        firstUpdatedAt.Should().Be("2026-03-31T12:02:01.4900045Z");
        DateTimeOffset.Parse(firstUpdatedAt!, CultureInfo.InvariantCulture).Should().Be(ClusterTimestamp);
    }

    [Fact]
    public async Task PullCheckpoint_WithDistinctSubMillisecondTimestampsInSameMillisecond_ShouldOrderWithoutRepulling()
    {
        // Arrange: two documents within the same millisecond differing only in sub-millisecond ticks.
        var earlierTime = new DateTimeOffset(2026, 3, 31, 12, 2, 1, TimeSpan.Zero).AddTicks(4_900_001);
        var laterTime = new DateTimeOffset(2026, 3, 31, 12, 2, 1, TimeSpan.Zero).AddTicks(4_900_045);

        // Choose IDs whose string ordering is opposite to timestamp ordering so we prove ordering uses sub-ms ticks.
        var earlierDocId = Guid.Parse("ffffffff-ffff-ffff-ffff-ffffffffffff");
        var laterDocId = Guid.Parse("00000000-0000-0000-0000-000000000001");

        var docs = new[]
        {
            new PreciseItem { Id = laterDocId, UpdatedAt = laterTime, IsDeleted = false, Topics = [] },
            new PreciseItem { Id = earlierDocId, UpdatedAt = earlierTime, IsDeleted = false, Topics = [] },
        };

        var executor = await BuildExecutorAsync(new InMemoryPreciseItemService(docs));

        // Act: pull one document per batch echoing checkpoints verbatim.
        var page1 = await PullAsync(executor, checkpoint: null, limit: 1);
        var page2 = await PullAsync(executor, checkpoint: page1.ToVariableDictionary(), limit: 1);
        var page3 = await PullAsync(executor, checkpoint: page2.ToVariableDictionary(), limit: 1);

        // Assert
        page1.DocumentIds.Should().Equal(earlierDocId);
        page1.UpdatedAt.Should().Be("2026-03-31T12:02:01.4900001Z");

        page2.DocumentIds.Should().Equal(laterDocId);
        page2.UpdatedAt.Should().Be("2026-03-31T12:02:01.4900045Z");

        page3.DocumentIds.Should().BeEmpty();
        page3.UpdatedAt.Should().Be("2026-03-31T12:02:01.4900045Z");
    }

    [Fact]
    public async Task PullCheckpoint_WithLegacyThreeDigitInput_ShouldParseAndAdvance()
    {
        // Arrange: a client holding a legacy 3-digit millisecond checkpoint (.490Z) pulls a document
        // stored at .4900045Z (45 ticks later in the same millisecond).
        var docId = Guid.NewGuid();
        var docs = new[]
        {
            new PreciseItem { Id = docId, UpdatedAt = ClusterTimestamp, IsDeleted = false, Topics = [] },
        };

        var executor = await BuildExecutorAsync(new InMemoryPreciseItemService(docs));

        var legacyCheckpoint = new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["lastDocumentId"] = Guid.NewGuid().ToString(),
            ["updatedAt"] = "2026-03-31T12:02:01.490Z",
        };

        // Act
        var pull = await PullAsync(executor, legacyCheckpoint, limit: 10);

        // Assert
        pull.DocumentIds.Should().Equal(docId);
        pull.UpdatedAt.Should().Be("2026-03-31T12:02:01.4900045Z");
    }

    private static async Task<IRequestExecutor> BuildExecutorAsync(InMemoryPreciseItemService service)
    {
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<PreciseItem>>(service);
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<PreciseItem>()
            .AddInMemorySubscriptions();

        return await services.BuildServiceProvider().GetRequestExecutorAsync();
    }

    private static async Task<PullPage> PullAsync(
        IRequestExecutor executor,
        Dictionary<string, object?>? checkpoint,
        int limit)
    {
        const string query = """
            query PullPreciseItems($checkpoint: PreciseItemInputCheckpoint, $limit: Int!) {
              pullPreciseItem(checkpoint: $checkpoint, limit: $limit) {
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

        var variables = new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["checkpoint"] = checkpoint,
            ["limit"] = limit,
        };

        var request = QueryRequestBuilder.New()
            .SetQuery(query)
            .SetVariableValues(variables)
            .Create();

        var result = await executor.ExecuteAsync(request);
        using var json = JsonDocument.Parse(result.ToJson());
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());

        var pull = json.RootElement.GetProperty("data").GetProperty("pullPreciseItem");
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

    private static string? GetFieldTypeName(JsonElement type, string fieldsPropertyName, string fieldName)
    {
        var fieldType = type.GetProperty(fieldsPropertyName)
            .EnumerateArray()
            .Single(field => string.Equals(field.GetProperty("name").GetString(), fieldName, StringComparison.Ordinal))
            .GetProperty("type");

        return fieldType.GetProperty("name").GetString()
            ?? fieldType.GetProperty("ofType").GetProperty("name").GetString();
    }

    private sealed record PullPage(
        IReadOnlyList<Guid> DocumentIds,
        string? LastDocumentId,
        string? UpdatedAt)
    {
        public Dictionary<string, object?> ToVariableDictionary() => new(StringComparer.Ordinal)
        {
            ["lastDocumentId"] = LastDocumentId,
            ["updatedAt"] = UpdatedAt,
        };
    }

    [GraphQLName("PreciseItem")]
    private sealed class PreciseItem : IReplicatedDocument
    {
        public required Guid Id { get; init; }

        public required DateTimeOffset UpdatedAt { get; set; }

        public required bool IsDeleted { get; set; }

        public List<string>? Topics { get; init; }
    }

    private sealed class InMemoryPreciseItemService : IDocumentService<PreciseItem>
    {
        private readonly Dictionary<Guid, PreciseItem> _documents;

        public InMemoryPreciseItemService(IEnumerable<PreciseItem> seed)
        {
            _documents = seed.ToDictionary(d => d.Id);
        }

        public IQueryable<PreciseItem> GetQueryableDocuments() => _documents.Values.AsQueryable();

        public Task<List<PreciseItem>> ExecuteQueryAsync(IQueryable<PreciseItem> query, CancellationToken cancellationToken) =>
            Task.FromResult(query.ToList());

        public Task<PreciseItem?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken) =>
            Task.FromResult(_documents.GetValueOrDefault(id));

        public Task<PreciseItem> CreateDocumentAsync(PreciseItem document, CancellationToken cancellationToken)
        {
            _documents[document.Id] = document;
            return Task.FromResult(document);
        }

        public Task<PreciseItem> UpdateDocumentAsync(PreciseItem document, CancellationToken cancellationToken)
        {
            _documents[document.Id] = document;
            return Task.FromResult(document);
        }

        public Task<PreciseItem> MarkAsDeletedAsync(PreciseItem document, CancellationToken cancellationToken)
        {
            document.IsDeleted = true;
            _documents[document.Id] = document;
            return Task.FromResult(document);
        }

        public bool AreDocumentsEqual(PreciseItem document1, PreciseItem document2) =>
            document1.Id == document2.Id
            && document1.UpdatedAt == document2.UpdatedAt
            && document1.IsDeleted == document2.IsDeleted;

        public Task SaveChangesAsync(CancellationToken cancellationToken) => Task.CompletedTask;
    }
}
