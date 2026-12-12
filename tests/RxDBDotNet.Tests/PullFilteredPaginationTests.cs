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
using RxDBDotNet.Tests.Setup;
using RxDBDotNet.Tests.Utils;

namespace RxDBDotNet.Tests;

[Collection("DockerSetup")]
public sealed class PullFilteredPaginationTests : IAsyncLifetime
{
    private const int PageSize = 2;

    private const string PullLiveDocQuery = """
        query PullFilteredLiveDocs($checkpoint: LiveDocInputCheckpoint, $limit: Int!, $where: LiveDocFilterInput) {
          pullLiveDoc(checkpoint: $checkpoint, limit: $limit, where: $where) {
            documents {
              id
              content
              workspaceId
              ownerId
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
    public async Task SmallPageFilteredPull_WithLiveAndTombstoneRowsAcrossScopes_ShouldPreventLeakageAndDeliverExactOnce()
    {
        // Arrange: create two isolated workspaces (scopes) and seed live + soft-deleted LiveDocs in each.
        _testContext = new TestScenarioBuilder().Build();
        var workspaceA = await _testContext.CreateWorkspaceAsync(_testContext.CancellationToken);
        var workspaceB = await _testContext.CreateWorkspaceAsync(_testContext.CancellationToken);
        var ownerA = await _testContext.CreateUserAsync(workspaceA, LiveDocs.GraphQLApi.Security.UserRole.StandardUser, _testContext.CancellationToken);
        var ownerB = await _testContext.CreateUserAsync(workspaceB, LiveDocs.GraphQLApi.Security.UserRole.StandardUser, _testContext.CancellationToken);

        var baseTime = new DateTimeOffset(2026, 4, 16, 8, 0, 0, TimeSpan.Zero);

        // Scope A: 5 rows (3 live + 2 tombstones), including an exact-timestamp tie pair spanning a page boundary.
        var scopeADocs = new (Guid Id, string Content, DateTimeOffset UpdatedAt, bool IsDeleted)[]
        {
            (Guid.NewGuid(), "scope-a-live-1", baseTime.AddMilliseconds(10), false),
            (Guid.NewGuid(), "scope-a-tombstone-1", baseTime.AddMilliseconds(20), true),
            (Guid.NewGuid(), "scope-a-live-2-tie", baseTime.AddMilliseconds(20), false),
            (Guid.NewGuid(), "scope-a-tombstone-2", baseTime.AddMilliseconds(30), true),
            (Guid.NewGuid(), "scope-a-live-3", baseTime.AddMilliseconds(40), false),
        };

        // Scope B: 4 interleaved rows (2 live + 2 tombstones) sharing timestamps with scope A.
        var scopeBDocs = new (Guid Id, string Content, DateTimeOffset UpdatedAt, bool IsDeleted)[]
        {
            (Guid.NewGuid(), "scope-b-live-1", baseTime.AddMilliseconds(10), false),
            (Guid.NewGuid(), "scope-b-tombstone-1", baseTime.AddMilliseconds(20), true),
            (Guid.NewGuid(), "scope-b-live-2", baseTime.AddMilliseconds(30), false),
            (Guid.NewGuid(), "scope-b-tombstone-2", baseTime.AddMilliseconds(45), true),
        };

        await SeedLiveDocsAsync(workspaceA.Id, ownerA.Id, scopeADocs);
        await SeedLiveDocsAsync(workspaceB.Id, ownerB.Id, scopeBDocs);

        var expectedScopeA = scopeADocs.ToDictionary(d => d.Id);
        var forbiddenScopeBIds = new HashSet<Guid>(scopeBDocs.Select(d => d.Id));

        // Act: paginate scope A with limit = 2 echoing response.checkpoint until empty page.
        var delivered = new List<PulledLiveDoc>();
        var seenIds = new HashSet<Guid>();
        PullCheckpoint? previousCheckpoint = null;
        PullCheckpoint? currentCheckpoint = null;
        PullPage? terminatingEmptyPage = null;
        var nonEmptyPageCount = 0;

        for (var iteration = 0; iteration < 10; iteration++)
        {
            var page = await PullLiveDocsForWorkspaceAsync(workspaceA.ReplicatedDocumentId, currentCheckpoint, PageSize);

            if (page.Documents.Count == 0)
            {
                terminatingEmptyPage = page;
                break;
            }

            nonEmptyPageCount++;

            foreach (var doc in page.Documents)
            {
                doc.WorkspaceId.Should().Be(workspaceA.ReplicatedDocumentId, "filtered pull must never leak cross-scope documents");
                forbiddenScopeBIds.Should().NotContain(doc.Id);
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

        // Assert: multi-page traversal completed with exact-once delivery of live + tombstone rows.
        nonEmptyPageCount.Should().Be(3, "5 rows at limit = 2 must span 3 non-empty pages (2 + 2 + 1)");
        terminatingEmptyPage.Should().NotBeNull("pagination must terminate on an empty page");
        delivered.Should().HaveCount(expectedScopeA.Count);
        seenIds.Should().BeEquivalentTo(expectedScopeA.Keys);

        foreach (var doc in delivered)
        {
            var expected = expectedScopeA[doc.Id];
            doc.IsDeleted.Should().Be(expected.IsDeleted);
            doc.Content.Should().Be(expected.Content);
        }

        // Verify strictly ascending (UpdatedAt, Id.ToString()) ordinal order.
        var expectedOrder = scopeADocs
            .OrderBy(d => d.UpdatedAt)
            .ThenBy(d => d.Id.ToString("D"), StringComparer.Ordinal)
            .Select(d => d.Id)
            .ToArray();
        delivered.Select(d => d.Id).Should().Equal(expectedOrder);

        // Terminating empty page echoes the final checkpoint unchanged.
        terminatingEmptyPage!.Checkpoint.LastDocumentId.Should().Be(previousCheckpoint!.LastDocumentId);
        terminatingEmptyPage.Checkpoint.UpdatedAtRaw.Should().Be(previousCheckpoint.UpdatedAtRaw);
    }

    private async Task SeedLiveDocsAsync(
        Guid workspaceEntityId,
        Guid ownerEntityId,
        IReadOnlyList<(Guid Id, string Content, DateTimeOffset UpdatedAt, bool IsDeleted)> rows)
    {
        var context = _testContext!;
        await using var scope = context.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();

        var entities = rows.Select(row => new LiveDoc
        {
            Id = Provider.Sql.Create(),
            ReplicatedDocumentId = row.Id,
            Content = row.Content,
            OwnerId = ownerEntityId,
            WorkspaceId = workspaceEntityId,
            UpdatedAt = row.UpdatedAt,
            IsDeleted = row.IsDeleted,
            Topics = [new Topic { Name = workspaceEntityId.ToString("D") }],
        }).ToList();

        await dbContext.LiveDocs.AddRangeAsync(entities, context.CancellationToken);
        await dbContext.SaveChangesAsync(context.CancellationToken);
    }

    private async Task<PullPage> PullLiveDocsForWorkspaceAsync(
        Guid workspaceReplicatedId,
        PullCheckpoint? checkpoint,
        int limit)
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
                query = PullLiveDocQuery,
                variables = new
                {
                    checkpoint = checkpointVar,
                    limit,
                    where = new
                    {
                        workspaceId = new
                        {
                            eq = workspaceReplicatedId,
                        },
                    },
                },
            },
            context.CancellationToken);

        var body = await response.Content.ReadAsStringAsync(context.CancellationToken);
        response.IsSuccessStatusCode.Should().BeTrue($"GraphQL endpoint returned {(int)response.StatusCode}: {body}");

        using var json = JsonDocument.Parse(body);
        json.RootElement.TryGetProperty("errors", out _).Should()
            .BeFalse($"expected clean pull response, got: {body}");

        var pull = json.RootElement.GetProperty("data").GetProperty("pullLiveDoc");
        var docs = pull.GetProperty("documents")
            .EnumerateArray()
            .Select(d => new PulledLiveDoc(
                d.GetProperty("id").GetGuid(),
                d.GetProperty("content").GetString()!,
                d.GetProperty("workspaceId").GetGuid(),
                d.GetProperty("isDeleted").GetBoolean()))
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

    private sealed record PulledLiveDoc(Guid Id, string Content, Guid WorkspaceId, bool IsDeleted);

    private sealed record PullCheckpoint(Guid? LastDocumentId, string? UpdatedAtRaw, DateTimeOffset? UpdatedAt);

    private sealed record PullPage(IReadOnlyList<PulledLiveDoc> Documents, PullCheckpoint Checkpoint);
}
