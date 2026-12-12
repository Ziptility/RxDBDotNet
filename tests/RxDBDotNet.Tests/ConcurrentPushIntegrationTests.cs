using System;
using System.Collections.Generic;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Json;
using System.Text.Json;
using System.Threading.Tasks;
using FluentAssertions;
using LiveDocs.GraphQLApi.Data;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using RxDBDotNet.Tests.Setup;
using RxDBDotNet.Tests.Utils;

namespace RxDBDotNet.Tests;

[Collection("DockerSetup")]
public sealed class ConcurrentPushIntegrationTests : IAsyncLifetime
{
    private const int ParallelWriterCount = 5;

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
    public async Task ParallelPushesRacingOnSameDocument_ShouldAvoidUnhandledErrorsAndConvergeOnRetry()
    {
        // Arrange: create an initial workspace and capture its master state.
        _testContext = new TestScenarioBuilder().Build();
        var (initialWorkspace, _) = await _testContext.HttpClient.CreateWorkspaceAsync(_testContext.CancellationToken);
        var workspaceId = initialWorkspace.Id!.Value;
        var initialTopics = initialWorkspace.Topics?.Value ?? [workspaceId.ToString()];
        var initialMaster = new
        {
            id = workspaceId,
            name = initialWorkspace.Name!.Value,
            updatedAt = initialWorkspace.UpdatedAt!.Value.ToUniversalTime().ToString("O"),
            isDeleted = initialWorkspace.IsDeleted!.Value,
            topics = initialTopics,
        };

        var candidateNames = Enumerable.Range(0, ParallelWriterCount)
            .Select(i => $"race{i}-{Guid.NewGuid():N}"[..24])
            .ToArray();

        // Use a start barrier so all 5 HTTP push mutations race concurrently against the same document.
        var startGate = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);

        var tasks = candidateNames.Select(async candidateName =>
        {
            await startGate.Task;
            return await PostPushWorkspaceAsync(
                [
                    new
                    {
                        assumedMasterState = initialMaster,
                        newDocumentState = new
                        {
                            id = workspaceId,
                            name = candidateName,
                            updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                            isDeleted = false,
                            topics = initialTopics,
                        },
                    },
                ]);
        }).ToArray();

        // Act 1: release all 5 parallel pushes simultaneously.
        startGate.SetResult();
        var results = await Task.WhenAll(tasks);

        // Assert 1: zero HTTP 500s or unhandled GraphQL/payload errors; at least 1 succeeds;
        // every competing push either succeeds (0 conflicts) or returns the deterministic conflict (1 conflict).
        var successCount = 0;
        foreach (var result in results)
        {
            result.TopLevelErrorCount.Should().Be(0, $"unexpected GraphQL error: {result.RawBody}");
            result.PayloadErrorCount.Should().Be(0, $"unexpected mutation error: {result.RawBody}");
            result.ConflictIds.Count.Should().BeOneOf([0, 1], "each single-row push must either succeed or return 1 conflict");

            if (result.ConflictIds.Count == 0)
            {
                successCount++;
            }
            else
            {
                result.ConflictIds[0].Should().Be(workspaceId);
            }
        }

        successCount.Should().BeGreaterThanOrEqualTo(1, "at least one racing writer must succeed");

        var latestServerState = await _testContext.HttpClient.GetWorkspaceByIdAsync(workspaceId, _testContext.CancellationToken);
        candidateNames.Should().Contain(latestServerState.Name);

        // Act 2: retry using the latest server state as assumedMasterState.
        var convergedName = $"conv-{Guid.NewGuid():N}"[..24];
        var retryResult = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = new
                    {
                        id = latestServerState.Id,
                        name = latestServerState.Name,
                        updatedAt = latestServerState.UpdatedAt.ToUniversalTime().ToString("O"),
                        isDeleted = latestServerState.IsDeleted,
                        topics = latestServerState.Topics?.ToList() ?? [],
                    },
                    newDocumentState = new
                    {
                        id = latestServerState.Id,
                        name = convergedName,
                        updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                        isDeleted = false,
                        topics = latestServerState.Topics?.ToList() ?? [],
                    },
                },
            ]);

        // Assert 2: retry succeeds cleanly and persists the converged state in SQL Server.
        retryResult.TopLevelErrorCount.Should().Be(0, retryResult.RawBody);
        retryResult.PayloadErrorCount.Should().Be(0, retryResult.RawBody);
        retryResult.ConflictIds.Should().BeEmpty();

        await using var scope = _testContext.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        var persisted = await dbContext.Workspaces
            .AsNoTracking()
            .SingleAsync(w => w.ReplicatedDocumentId == workspaceId, _testContext.CancellationToken);
        persisted.Name.Should().Be(convergedName);
        persisted.IsDeleted.Should().BeFalse();
    }

    private async Task<PushOutcome> PostPushWorkspaceAsync(IReadOnlyList<object?> pushRows)
    {
        var context = _testContext!;
        using var request = new HttpRequestMessage(HttpMethod.Post, "/graphql")
        {
            Content = JsonContent.Create(new
            {
                query = PushWorkspaceMutation,
                variables = new
                {
                    input = new
                    {
                        workspacePushRow = pushRows,
                    },
                },
            }),
        };

        using var response = await context.HttpClient.SendAsync(request, context.CancellationToken);
        var rawBody = await response.Content.ReadAsStringAsync(context.CancellationToken);
        response.IsSuccessStatusCode.Should().BeTrue($"GraphQL endpoint returned {(int)response.StatusCode}: {rawBody}");

        using var json = JsonDocument.Parse(rawBody);
        var topLevelErrorCount = json.RootElement.TryGetProperty("errors", out var topErrors) && topErrors.ValueKind == JsonValueKind.Array
            ? topErrors.GetArrayLength()
            : 0;

        var payload = json.RootElement.GetProperty("data").GetProperty("pushWorkspace");
        var payloadErrorCount = payload.TryGetProperty("errors", out var payloadErrors) && payloadErrors.ValueKind == JsonValueKind.Array
            ? payloadErrors.GetArrayLength()
            : 0;

        var conflictIds = payload.GetProperty("workspace")
            .EnumerateArray()
            .Select(d => d.GetProperty("id").GetGuid())
            .ToList();

        return new PushOutcome(rawBody, topLevelErrorCount, payloadErrorCount, conflictIds);
    }

    private sealed record PushOutcome(
        string RawBody,
        int TopLevelErrorCount,
        int PayloadErrorCount,
        IReadOnlyList<Guid> ConflictIds);
}
