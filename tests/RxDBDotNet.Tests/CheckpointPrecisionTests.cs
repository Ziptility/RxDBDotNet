using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net.Http.Json;
using System.Text.Json;
using System.Threading.Tasks;
using FluentAssertions;
using Microsoft.Extensions.DependencyInjection;
using RxDBDotNet.Services;
using RxDBDotNet.Tests.Setup;

namespace RxDBDotNet.Tests;

[Collection("DockerSetup")]
public sealed class CheckpointPrecisionTests : IAsyncLifetime
{
    private const int PullBatchSize = 2;
    private const int DocumentCount = 3;

    private TestContext TestContext { get; set; } = null!;

    public Task InitializeAsync()
    {
        return Task.CompletedTask;
    }

    public async Task DisposeAsync()
    {
        await TestContext.DisposeAsync();
    }

    [Fact]
    public async Task PullCheckpoint_WithSubMillisecondTimestamp_ShouldAdvanceAcrossEqualTimestampCluster()
    {
        // Arrange: register a deterministic document service whose public push path stores every
        // document with the same datetimeoffset(7)-representable timestamp. This reproduces the
        // equal-timestamp state that can result from a bulk database update while keeping all test
        // data creation on the GraphQL HTTP boundary.
        TestContext = new TestScenarioBuilder()
            .ConfigureServices(services =>
            {
                services.AddSingleton<PrecisionTestState>();
                services.AddScoped<IDocumentService<PreciseDocument>, PreciseDocumentService>();
            })
            .ConfigureReplicatedDocument<PreciseDocument>()
            .Build();

        await AssertCheckpointTimestampScalarScopeAsync();

        var expectedIds = Enumerable.Range(1, DocumentCount)
            .Select(_ => Guid.NewGuid())
            .ToArray();

        await PushDocumentsAsync(expectedIds);

        // Act: echo each server checkpoint back verbatim, as the RxDB GraphQL replication plugin does.
        var seenIds = new HashSet<Guid>();
        JsonElement? checkpoint = null;
        string? firstCheckpointUpdatedAt = null;
        var terminated = false;

        for (var iteration = 0; iteration < DocumentCount + 2; iteration++)
        {
            var pull = await PullDocumentsAsync(checkpoint);
            firstCheckpointUpdatedAt ??= pull.Checkpoint.GetProperty("updatedAt").GetString();

            foreach (var id in pull.DocumentIds)
            {
                seenIds.Add(id).Should()
                    .BeTrue($"document {id} should be returned exactly once while the checkpoint advances");
            }

            checkpoint = pull.Checkpoint;

            if (pull.DocumentIds.Count < PullBatchSize)
            {
                terminated = true;
                break;
            }
        }

        // Assert: the timestamp survives the complete output/input round trip, which makes the
        // UpdatedAt equality branch and its ID tie-break reachable on the second request.
        terminated.Should().BeTrue("a finite equal-timestamp cluster must not keep returning full pages");
        seenIds.Should().BeEquivalentTo(expectedIds);
        firstCheckpointUpdatedAt.Should().Be("2026-03-31T12:02:01.4900045Z");
        DateTimeOffset.Parse(firstCheckpointUpdatedAt!, CultureInfo.InvariantCulture).Should()
            .Be(PreciseDocumentService.StoredUpdatedAt);
    }

    [Fact]
    public async Task PullCheckpoint_WithLegacyThreeDigitInput_ShouldRemainCompatibleAgainstSqlServer()
    {
        // Arrange
        TestContext = new TestScenarioBuilder()
            .ConfigureServices(services =>
            {
                services.AddSingleton<PrecisionTestState>();
                services.AddScoped<IDocumentService<PreciseDocument>, PreciseDocumentService>();
            })
            .ConfigureReplicatedDocument<PreciseDocument>()
            .Build();

        var expectedId = Guid.NewGuid();
        await PushDocumentsAsync([expectedId]);

        using var legacyCheckpointDoc = JsonDocument.Parse(
            $$"""{"lastDocumentId":"{{Guid.NewGuid()}}","updatedAt":"2026-03-31T12:02:01.490Z"}""");

        // Act: pass a legacy 3-digit millisecond checkpoint (.490Z) against a document stored at .4900045Z.
        var pull = await PullDocumentsAsync(legacyCheckpointDoc.RootElement);

        // Assert
        pull.DocumentIds.Should().ContainSingle().Which.Should().Be(expectedId);
        pull.Checkpoint.GetProperty("updatedAt").GetString().Should().Be("2026-03-31T12:02:01.4900045Z");
    }

    private async Task PushDocumentsAsync(IReadOnlyCollection<Guid> documentIds)
    {
        const string mutation = """
            mutation SeedPreciseDocuments($input: PushPreciseDocumentInput!) {
              pushPreciseDocument(input: $input) {
                preciseDocument {
                  id
                }
              }
            }
            """;

        var pushRows = documentIds.Select(id => new
        {
            assumedMasterState = (object?)null,
            newDocumentState = new
            {
                id,
                updatedAt = "2000-01-01T00:00:00.000Z",
                isDeleted = false,
                topics = Array.Empty<string>(),
            },
        });

        using var responseJson = await PostGraphQLAsync(new
        {
            query = mutation,
            variables = new
            {
                input = new
                {
                    preciseDocumentPushRow = pushRows,
                },
            },
        });
    }

    private async Task AssertCheckpointTimestampScalarScopeAsync()
    {
        const string query = """
            query CheckpointTimestampScalarScope {
              checkpoint: __type(name: "Checkpoint") {
                fields {
                  name
                  type { name ofType { name } }
                }
              }
              checkpointInput: __type(name: "PreciseDocumentInputCheckpoint") {
                inputFields {
                  name
                  type { name ofType { name } }
                }
              }
              document: __type(name: "PreciseDocument") {
                fields {
                  name
                  type { name ofType { name } }
                }
              }
            }
            """;

        using var responseJson = await PostGraphQLAsync(new
        {
            query,
        });
        var data = responseJson.RootElement.GetProperty("data");

        GetFieldTypeName(data.GetProperty("checkpoint"), "fields", "updatedAt").Should()
            .Be("ReplicationCheckpointDateTime");
        GetFieldTypeName(data.GetProperty("checkpointInput"), "inputFields", "updatedAt").Should()
            .Be("ReplicationCheckpointDateTime");
        GetFieldTypeName(data.GetProperty("document"), "fields", "updatedAt").Should()
            .Be("DateTime", "ordinary document timestamps should retain the existing API scalar");
    }

    private static string? GetFieldTypeName(JsonElement type, string fieldsPropertyName, string fieldName)
    {
        var fieldType = type.GetProperty(fieldsPropertyName)
            .EnumerateArray()
            .Single(field => string.Equals(field.GetProperty("name").GetString(), fieldName, StringComparison.Ordinal))
            .GetProperty("type");

        var typeName = fieldType.GetProperty("name").GetString();
        return typeName ?? fieldType.GetProperty("ofType").GetProperty("name").GetString();
    }

    private async Task<PullResult> PullDocumentsAsync(JsonElement? checkpoint)
    {
        const string query = """
            query PullPreciseDocuments($checkpoint: PreciseDocumentInputCheckpoint, $limit: Int!) {
              pullPreciseDocument(checkpoint: $checkpoint, limit: $limit) {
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

        using var responseJson = await PostGraphQLAsync(new
        {
            query,
            variables = new
            {
                checkpoint,
                limit = PullBatchSize,
            },
        });
        var pull = responseJson.RootElement.GetProperty("data")
            .GetProperty("pullPreciseDocument");
        var checkpointJson = pull.GetProperty("checkpoint");

        return new PullResult(
            pull.GetProperty("documents")
                .EnumerateArray()
                .Select(document => document.GetProperty("id").GetGuid())
                .ToList(),
            checkpointJson.Clone());
    }

    private async Task<JsonDocument> PostGraphQLAsync(object request)
    {
        using var response = await TestContext.HttpClient.PostAsJsonAsync(
            "/graphql",
            request,
            TestContext.CancellationToken);
        var responseBody = await response.Content.ReadAsStringAsync(TestContext.CancellationToken);
        response.IsSuccessStatusCode.Should()
            .BeTrue($"the GraphQL endpoint returned {(int)response.StatusCode}: {responseBody}");

        JsonDocument responseJson;
        try
        {
            responseJson = JsonDocument.Parse(responseBody);
        }
        catch (JsonException exception)
        {
            throw new InvalidOperationException(
                $"The GraphQL endpoint returned invalid JSON: {responseBody}",
                exception);
        }

        responseJson.RootElement.TryGetProperty("errors", out _).Should()
            .BeFalse($"the GraphQL response should not contain errors: {responseJson.RootElement.GetRawText()}");
        return responseJson;
    }

    private sealed record PullResult(
        IReadOnlyList<Guid> DocumentIds,
        JsonElement Checkpoint);
}
