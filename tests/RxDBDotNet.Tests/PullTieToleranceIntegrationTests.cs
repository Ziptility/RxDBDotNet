using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net.Http.Json;
using System.Text.Json;
using System.Threading.Tasks;
using FluentAssertions;
using LiveDocs.GraphQLApi.Data;
using LiveDocs.GraphQLApi.Models.Entities;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using RT.Comb;
using RxDBDotNet.Services;
using RxDBDotNet.Tests.Setup;

namespace RxDBDotNet.Tests;

[Collection("DockerSetup")]
public sealed class PullTieToleranceIntegrationTests : IAsyncLifetime
{
    private const string PullPreciseDocumentQuery = """
        query PullPreciseDocuments($checkpoint: PreciseDocumentInputCheckpoint, $limit: Int!) {
          pullPreciseDocument(checkpoint: $checkpoint, limit: $limit) {
            documents {
              id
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

    private TestContext? _testContext;
    private string? _seededPrefix;

    public Task InitializeAsync()
    {
        return Task.CompletedTask;
    }

    public async Task DisposeAsync()
    {
        if (_testContext != null)
        {
            if (!string.IsNullOrEmpty(_seededPrefix))
            {
                await using var scope = _testContext.Factory.Services.CreateAsyncScope();
                var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
                await dbContext.Workspaces
                    .Where(w => w.Name.StartsWith(_seededPrefix))
                    .ExecuteDeleteAsync();
            }

            await _testContext.DisposeAsync();
        }
    }

    [Theory]
    [InlineData(3, 100, 0)]
    [InlineData(250, 100, 2)]
    public async Task PullDocuments_WithExactTimestampTieGroup_ShouldTerminateDeliverExactOnceAndAdvanceCheckpoints(
        int tieGroupSize,
        int pageSize,
        int expectedInteriorTieBoundaries)
    {
        // Arrange: seed tieGroupSize documents sharing the exact same datetimeoffset(7) timestamp
        // plus one sentinel document +1ms later in SQL Server.
        var state = new PrecisionTestState();
        _seededPrefix = state.WorkspaceNamePrefix;
        _testContext = new TestScenarioBuilder()
            .ConfigureServices(services =>
            {
                services.AddSingleton(state);
                services.AddScoped<IDocumentService<PreciseDocument>, PreciseDocumentService>();
            })
            .ConfigureReplicatedDocument<PreciseDocument>()
            .Build();

        var tieTimestamp = new DateTimeOffset(2026, 4, 15, 14, 30, 0, TimeSpan.Zero).AddTicks(4_900_045);
        var sentinelTimestamp = tieTimestamp.AddMilliseconds(1);

        var tieIds = Enumerable.Range(0, tieGroupSize)
            .Select(_ => Guid.NewGuid())
            .ToArray();
        var sentinelId = Guid.NewGuid();

        await SeedWorkspacesAsync(state.WorkspaceNamePrefix, tieIds, tieTimestamp, sentinelId, sentinelTimestamp);

        var tieIdSet = new HashSet<Guid>(tieIds);
        var expectedAllIds = new HashSet<Guid>(tieIds) { sentinelId };

        // Act: iterate pullPreciseDocument echoing response.checkpoint until empty page, with bounded cap.
        var maxIterations = ((tieGroupSize + 1 + pageSize - 1) / pageSize) + 2;
        var delivered = new List<PulledPreciseDoc>();
        var seenIds = new HashSet<Guid>();
        var nonEmptyPages = new List<PullPage>();
        PullCheckpoint? previousCheckpoint = null;
        PullCheckpoint? currentCheckpoint = null;
        PullPage? terminatingEmptyPage = null;

        for (var iteration = 0; iteration < maxIterations; iteration++)
        {
            var page = await PullPageAsync(currentCheckpoint, pageSize);

            if (page.Documents.Count == 0)
            {
                terminatingEmptyPage = page;
                break;
            }

            nonEmptyPages.Add(page);

            foreach (var doc in page.Documents)
            {
                seenIds.Add(doc.Id).Should().BeTrue($"document {doc.Id} must be delivered at most once");
                delivered.Add(doc);
            }

            if (previousCheckpoint != null)
            {
                CompareCheckpoints(page.Checkpoint, previousCheckpoint).Should()
                    .BeGreaterThan(0, "each non-empty page must strictly advance the checkpoint");
            }

            previousCheckpoint = page.Checkpoint;
            currentCheckpoint = page.Checkpoint;
        }

        // Assert: bounded termination and exact-once delivery (0 missing, 0 duplicates, 0 unexpected).
        terminatingEmptyPage.Should().NotBeNull("pull iteration must terminate with an empty page within bounded steps");
        delivered.Should().HaveCount(tieGroupSize + 1);
        seenIds.Should().BeEquivalentTo(expectedAllIds);

        // Strictly ascending (UpdatedAt, Id.ToString()) ordinal order across all delivered rows.
        // The first tieGroupSize items share tieTimestamp and must be strictly ordered by Id.ToString().
        var expectedTieOrder = tieIds
            .OrderBy(id => id.ToString("D"), StringComparer.Ordinal)
            .ToArray();
        delivered.Take(tieGroupSize)
            .Select(d => d.Id)
            .Should()
            .Equal(expectedTieOrder, "tie-group rows must be delivered in strictly ascending Id.ToString() ordinal order");

        // Sentinel arrives strictly after the entire tie group.
        delivered[^1].Id.Should().Be(sentinelId, "the +1ms sentinel must arrive strictly after all tie-group rows");

        // Verify exact interior tie-boundary count across pages.
        var interiorTieBoundaries = 0;
        for (var i = 0; i < nonEmptyPages.Count - 1; i++)
        {
            var pageEndId = nonEmptyPages[i].Documents[^1].Id;
            var nextPageStartId = nonEmptyPages[i + 1].Documents[0].Id;
            if (tieIdSet.Contains(pageEndId) && tieIdSet.Contains(nextPageStartId))
            {
                interiorTieBoundaries++;
            }
        }

        interiorTieBoundaries.Should().Be(expectedInteriorTieBoundaries);

        // Final empty page echoes the last checkpoint unchanged.
        terminatingEmptyPage!.Checkpoint.LastDocumentId.Should().Be(previousCheckpoint!.LastDocumentId);
        terminatingEmptyPage.Checkpoint.UpdatedAtRaw.Should().Be(previousCheckpoint.UpdatedAtRaw);
        terminatingEmptyPage.Checkpoint.UpdatedAt.Should().Be(sentinelTimestamp);
    }

    [Fact]
    public async Task DocumentDerivedResumeKey_WithSubMillisecondTimestamp_ReDeliversInsteadOfTerminating()
    {
        // Arrange: seed one document at +0.3ms (3,000 ticks = 300,000ns) on SQL Server DATETIMEOFFSET(7).
        var state = new PrecisionTestState();
        _seededPrefix = state.WorkspaceNamePrefix;
        _testContext = new TestScenarioBuilder()
            .ConfigureServices(services =>
            {
                services.AddSingleton(state);
                services.AddScoped<IDocumentService<PreciseDocument>, PreciseDocumentService>();
            })
            .ConfigureReplicatedDocument<PreciseDocument>()
            .Build();

        var subMillisecondTimestamp = new DateTimeOffset(2026, 4, 15, 14, 30, 0, TimeSpan.Zero).AddTicks(3_000);
        var docId = Guid.NewGuid();
        await SeedSingleWorkspaceAsync(state.WorkspaceNamePrefix, docId, subMillisecondTimestamp);

        // Act 1: initial pull returns the document and its 7-digit checkpoint.
        var initialPage = await PullPageAsync(checkpoint: null, limit: 10);

        initialPage.Documents.Should().ContainSingle();
        var deliveredDoc = initialPage.Documents[0];
        deliveredDoc.Id.Should().Be(docId);

        // Checkpoint preserves 7 fractional digits while the document's stock DateTime field truncates to 3 digits.
        initialPage.Checkpoint.UpdatedAtRaw.Should().Be("2026-04-15T14:30:00.0003000Z");
        deliveredDoc.UpdatedAtRaw.Should().Be("2026-04-15T14:30:00.000Z");

        // Act 2: resuming from response.checkpoint terminates with 0 documents and echoes checkpoint unchanged.
        var checkpointResumePage = await PullPageAsync(initialPage.Checkpoint, limit: 10);
        checkpointResumePage.Documents.Should().BeEmpty("resuming from the 7-digit server checkpoint must terminate cleanly");
        checkpointResumePage.Checkpoint.LastDocumentId.Should().Be(docId);
        checkpointResumePage.Checkpoint.UpdatedAtRaw.Should().Be(initialPage.Checkpoint.UpdatedAtRaw);

        // Act 3: resuming from the document's millisecond-truncated updatedAt re-delivers the same document.
        var documentDerivedCheckpoint = new PullCheckpoint(
            docId,
            deliveredDoc.UpdatedAtRaw,
            DateTimeOffset.Parse(deliveredDoc.UpdatedAtRaw, CultureInfo.InvariantCulture));
        var truncatedResumePage = await PullPageAsync(documentDerivedCheckpoint, limit: 10);

        truncatedResumePage.Documents.Should()
            .ContainSingle("resuming from millisecond-truncated document.updatedAt loses sub-ms ticks and re-delivers the row")
            .Which.Id.Should().Be(docId);
    }

    private async Task SeedWorkspacesAsync(
        string prefix,
        IReadOnlyList<Guid> tieIds,
        DateTimeOffset tieTimestamp,
        Guid sentinelId,
        DateTimeOffset sentinelTimestamp)
    {
        var context = _testContext!;
        await using var scope = context.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();

        var entities = new List<Workspace>(tieIds.Count + 1);
        for (var i = 0; i < tieIds.Count; i++)
        {
            entities.Add(new Workspace
            {
                Id = Provider.Sql.Create(),
                ReplicatedDocumentId = tieIds[i],
                Name = $"{prefix}-t{i:D4}",
                UpdatedAt = tieTimestamp,
                IsDeleted = false,
                Topics = [],
            });
        }

        entities.Add(new Workspace
        {
            Id = Provider.Sql.Create(),
            ReplicatedDocumentId = sentinelId,
            Name = $"{prefix}-sent",
            UpdatedAt = sentinelTimestamp,
            IsDeleted = false,
            Topics = [],
        });

        await dbContext.Workspaces.AddRangeAsync(entities, context.CancellationToken);
        await dbContext.SaveChangesAsync(context.CancellationToken);
    }

    private async Task SeedSingleWorkspaceAsync(string prefix, Guid docId, DateTimeOffset updatedAt)
    {
        var context = _testContext!;
        await using var scope = context.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();

        await dbContext.Workspaces.AddAsync(
            new Workspace
            {
                Id = Provider.Sql.Create(),
                ReplicatedDocumentId = docId,
                Name = $"{prefix}-sub",
                UpdatedAt = updatedAt,
                IsDeleted = false,
                Topics = [],
            },
            context.CancellationToken);
        await dbContext.SaveChangesAsync(context.CancellationToken);
    }

    private async Task<PullPage> PullPageAsync(PullCheckpoint? checkpoint, int limit)
    {
        var context = _testContext!;
        object? checkpointVar = checkpoint == null
            ? null
            : new
            {
                lastDocumentId = checkpoint.LastDocumentId?.ToString("D"),
                updatedAt = checkpoint.UpdatedAtRaw,
            };

        using var response = await context.HttpClient.PostAsJsonAsync(
            "/graphql",
            new
            {
                query = PullPreciseDocumentQuery,
                variables = new
                {
                    checkpoint = checkpointVar,
                    limit,
                },
            },
            context.CancellationToken);

        var body = await response.Content.ReadAsStringAsync(context.CancellationToken);
        response.IsSuccessStatusCode.Should().BeTrue($"GraphQL endpoint returned {(int)response.StatusCode}: {body}");

        using var json = JsonDocument.Parse(body);
        json.RootElement.TryGetProperty("errors", out _).Should()
            .BeFalse($"expected clean pull response, got: {body}");

        var pull = json.RootElement.GetProperty("data").GetProperty("pullPreciseDocument");
        var docs = pull.GetProperty("documents")
            .EnumerateArray()
            .Select(d => new PulledPreciseDoc(
                d.GetProperty("id").GetGuid(),
                d.GetProperty("updatedAt").GetString()!))
            .ToList();

        var cp = pull.GetProperty("checkpoint");
        var lastIdRaw = cp.GetProperty("lastDocumentId").GetString();
        var updatedAtRaw = cp.GetProperty("updatedAt").GetString();

        var parsedCheckpoint = new PullCheckpoint(
            string.IsNullOrEmpty(lastIdRaw) ? null : Guid.Parse(lastIdRaw),
            updatedAtRaw,
            string.IsNullOrEmpty(updatedAtRaw) ? null : DateTimeOffset.Parse(updatedAtRaw, CultureInfo.InvariantCulture));

        return new PullPage(docs, parsedCheckpoint);
    }

    private static int CompareCheckpoints(PullCheckpoint left, PullCheckpoint right)
    {
        var leftTs = left.UpdatedAt ?? DateTimeOffset.MinValue;
        var rightTs = right.UpdatedAt ?? DateTimeOffset.MinValue;
        var tsCompare = leftTs.CompareTo(rightTs);
        if (tsCompare != 0)
        {
            return tsCompare;
        }

        var leftId = (left.LastDocumentId ?? Guid.Empty).ToString("D");
        var rightId = (right.LastDocumentId ?? Guid.Empty).ToString("D");
        return string.CompareOrdinal(leftId, rightId);
    }

    private sealed record PulledPreciseDoc(Guid Id, string UpdatedAtRaw);

    private sealed record PullCheckpoint(Guid? LastDocumentId, string? UpdatedAtRaw, DateTimeOffset? UpdatedAt);

    private sealed record PullPage(IReadOnlyList<PulledPreciseDoc> Documents, PullCheckpoint Checkpoint);
}
