using System;
using System.Collections.Generic;
using System.Net.Http.Json;
using System.Text.Json;
using System.Threading.Tasks;
using FluentAssertions;
using LiveDocs.GraphQLApi.Data;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using RxDBDotNet.Tests.Model;
using RxDBDotNet.Tests.Setup;
using RxDBDotNet.Tests.Utils;

namespace RxDBDotNet.Tests;

[Collection("DockerSetup")]
public sealed class PushTombstoneAndIdempotencyTests : IAsyncLifetime
{
    private const string PushWorkspaceMutation = """
        mutation PushWorkspace($input: PushWorkspaceInput!) {
          pushWorkspace(input: $input) {
            workspace {
              id
              name
              updatedAt
              isDeleted
              topics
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
    public async Task OfflineClient_PushingStaleEditAgainstServerSoftDeletedDocument_ShouldReturnServerTombstoneConflict()
    {
        // Arrange: create a live workspace, capture the offline client's stale snapshot,
        // then soft-delete the document on the server.
        _testContext = new TestScenarioBuilder().Build();
        var (liveSnapshot, _) = await _testContext.HttpClient.CreateWorkspaceAsync(_testContext.CancellationToken);
        var workspaceId = liveSnapshot.Id!.Value;
        var originalName = liveSnapshot.Name!.Value;

        using (var deleteJson = await PostPushWorkspaceAsync(
                   [
                       new
                       {
                           assumedMasterState = ToWorkspaceInput(liveSnapshot),
                           newDocumentState = CreateWorkspaceInput(
                               workspaceId,
                               originalName,
                               liveSnapshot.Topics?.Value,
                               isDeleted: true),
                       },
                   ]))
        {
            var deleteConflicts = AssertCleanPushPayload(deleteJson);
            deleteConflicts.GetArrayLength().Should().Be(0);
        }

        // Act: offline client pushes a stale edit based on the pre-delete snapshot.
        var staleEditedName = $"stale-{Guid.NewGuid():N}"[..24];
        using var staleEditJson = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = ToWorkspaceInput(liveSnapshot),
                    newDocumentState = CreateWorkspaceInput(
                        workspaceId,
                        staleEditedName,
                        liveSnapshot.Topics?.Value,
                        isDeleted: false),
                },
            ]);

        // Assert: clean GraphQL response returning server tombstone (isDeleted = true) as conflict.
        var conflicts = AssertCleanPushPayload(staleEditJson);
        conflicts.GetArrayLength().Should().Be(1);
        conflicts[0].GetProperty("id").GetGuid().Should().Be(workspaceId);
        conflicts[0].GetProperty("isDeleted").GetBoolean().Should().BeTrue();
        conflicts[0].GetProperty("name").GetString().Should().Be(originalName);

        await using var scope = _testContext.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        var persisted = await dbContext.Workspaces
            .AsNoTracking()
            .SingleAsync(w => w.ReplicatedDocumentId == workspaceId, _testContext.CancellationToken);
        persisted.IsDeleted.Should().BeTrue();
        persisted.Name.Should().Be(originalName);
    }

    [Fact]
    public async Task StaleClient_PushingSoftDeleteForAlreadyDeletedDocument_ShouldConflictThenSucceedIdempotentlyWithTombstoneMaster()
    {
        // Arrange: create a workspace and soft-delete it server-side.
        _testContext = new TestScenarioBuilder().Build();
        var (liveSnapshot, _) = await _testContext.HttpClient.CreateWorkspaceAsync(_testContext.CancellationToken);
        var workspaceId = liveSnapshot.Id!.Value;
        var originalName = liveSnapshot.Name!.Value;

        using (var firstDeleteJson = await PostPushWorkspaceAsync(
                   [
                       new
                       {
                           assumedMasterState = ToWorkspaceInput(liveSnapshot),
                           newDocumentState = CreateWorkspaceInput(
                               workspaceId,
                               originalName,
                               liveSnapshot.Topics?.Value,
                               isDeleted: true),
                       },
                   ]))
        {
            AssertCleanPushPayload(firstDeleteJson).GetArrayLength().Should().Be(0);
        }

        // Act 1: stale client (assuming isDeleted = false) pushes soft-delete (isDeleted = true).
        using var staleDeleteJson = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = ToWorkspaceInput(liveSnapshot),
                    newDocumentState = CreateWorkspaceInput(
                        workspaceId,
                        originalName,
                        liveSnapshot.Topics?.Value,
                        isDeleted: true),
                },
            ]);

        // Assert 1: returns server tombstone conflict cleanly without unhandled errors.
        var conflicts = AssertCleanPushPayload(staleDeleteJson);
        conflicts.GetArrayLength().Should().Be(1);
        var tombstoneConflict = conflicts[0];
        tombstoneConflict.GetProperty("id").GetGuid().Should().Be(workspaceId);
        tombstoneConflict.GetProperty("isDeleted").GetBoolean().Should().BeTrue();

        var tombstoneTopics = new List<string>();
        if (tombstoneConflict.TryGetProperty("topics", out var topicsElement) && topicsElement.ValueKind == JsonValueKind.Array)
        {
            foreach (var topic in topicsElement.EnumerateArray())
            {
                tombstoneTopics.Add(topic.GetString()!);
            }
        }

        var tombstoneMaster = new
        {
            id = tombstoneConflict.GetProperty("id").GetGuid(),
            name = tombstoneConflict.GetProperty("name").GetString()!,
            updatedAt = tombstoneConflict.GetProperty("updatedAt").GetString()!,
            isDeleted = tombstoneConflict.GetProperty("isDeleted").GetBoolean(),
            topics = tombstoneTopics,
        };

        // Act 2: pushing soft-delete matching the server tombstone master state succeeds idempotently.
        using var idempotentDeleteJson = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = tombstoneMaster,
                    newDocumentState = CreateWorkspaceInput(
                        workspaceId,
                        originalName,
                        tombstoneTopics,
                        isDeleted: true),
                },
            ]);

        // Assert 2: idempotent delete succeeds with zero conflicts and preserves tombstone state.
        var idempotentConflicts = AssertCleanPushPayload(idempotentDeleteJson);
        idempotentConflicts.GetArrayLength().Should().Be(0);

        await using var scope = _testContext.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        var persisted = await dbContext.Workspaces
            .AsNoTracking()
            .SingleAsync(w => w.ReplicatedDocumentId == workspaceId, _testContext.CancellationToken);
        persisted.IsDeleted.Should().BeTrue();
        persisted.Name.Should().Be(originalName);
    }

    private async Task<JsonDocument> PostPushWorkspaceAsync(IReadOnlyList<object?> pushRows)
    {
        var context = _testContext!;
        using var response = await context.HttpClient.PostAsJsonAsync(
            "/graphql",
            new
            {
                query = PushWorkspaceMutation,
                variables = new
                {
                    input = new
                    {
                        workspacePushRow = pushRows,
                    },
                },
            },
            context.CancellationToken);

        var body = await response.Content.ReadAsStringAsync(context.CancellationToken);
        response.IsSuccessStatusCode.Should().BeTrue($"GraphQL endpoint returned {(int)response.StatusCode}: {body}");
        return JsonDocument.Parse(body);
    }

    private static JsonElement AssertCleanPushPayload(JsonDocument json)
    {
        json.RootElement.TryGetProperty("errors", out _).Should()
            .BeFalse($"expected clean GraphQL response, got: {json.RootElement.GetRawText()}");

        var payload = json.RootElement.GetProperty("data").GetProperty("pushWorkspace");
        payload.GetProperty("errors").ValueKind.Should().Be(JsonValueKind.Null);

        var documents = payload.GetProperty("workspace");
        documents.ValueKind.Should().Be(JsonValueKind.Array);
        return documents;
    }

    private static object ToWorkspaceInput(WorkspaceInputGql workspace)
    {
        return new
        {
            id = workspace.Id!.Value,
            name = workspace.Name!.Value,
            updatedAt = workspace.UpdatedAt!.Value.ToUniversalTime().ToString("O"),
            isDeleted = workspace.IsDeleted!.Value,
            topics = workspace.Topics?.Value ?? [],
        };
    }

    private static object CreateWorkspaceInput(
        Guid id,
        string name,
        IEnumerable<string>? topics,
        bool isDeleted)
    {
        return new
        {
            id,
            name,
            updatedAt = DateTimeOffset.UtcNow.ToString("O"),
            isDeleted,
            topics = topics ?? [id.ToString()],
        };
    }
}
