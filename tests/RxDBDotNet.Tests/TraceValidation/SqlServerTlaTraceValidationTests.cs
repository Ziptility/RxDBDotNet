// tests/RxDBDotNet.Tests/TraceValidation/SqlServerTlaTraceValidationTests.cs

using System;
using System.Collections.Generic;
using System.Data;
using System.Diagnostics;
using System.Globalization;
using System.IdentityModel.Tokens.Jwt;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Claims;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using FluentAssertions;
using LiveDocs.GraphQLApi.Data;
using LiveDocs.GraphQLApi.Infrastructure;
using LiveDocs.GraphQLApi.Models.Entities;
using LiveDocs.GraphQLApi.Models.Replication;
using LiveDocs.GraphQLApi.Security;
using LiveDocs.GraphQLApi.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using RT.Comb;
using RxDBDotNet.Diagnostics;
using RxDBDotNet.Documents;
using RxDBDotNet.Services;
using RxDBDotNet.SqlServer;
using RxDBDotNet.Tests.Model;
using RxDBDotNet.Tests.Setup;
using RxDBDotNet.Tests.Utils;
using IOPath = System.IO.Path;

namespace RxDBDotNet.Tests.TraceValidation;

[Collection("DockerSetup")]
public sealed class SqlServerTlaTraceValidationTests : IAsyncLifetime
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

    private const string PullWorkspacesByIdsQuery = """
        query PullWorkspacesByIds($checkpoint: WorkspaceInputCheckpoint, $limit: Int!, $ids: [UUID!]) {
          pullWorkspace(checkpoint: $checkpoint, limit: $limit, where: { id: { in: $ids } }) {
            documents {
              id
              name
              updatedAt
              isDeleted
              topics
            }
            checkpoint {
              lastDocumentId
              updatedAt
            }
          }
        }
        """;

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
            try
            {
                if (!string.IsNullOrEmpty(_seededPrefix))
                {
                    await using var scope = _testContext.Factory.Services.CreateAsyncScope();
                    var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();

                    await dbContext.LiveDocs
                        .Where(d => d.Workspace!.Name.StartsWith(_seededPrefix)
                                    || d.Owner!.Workspace!.Name.StartsWith(_seededPrefix))
                        .ExecuteDeleteAsync();

                    await dbContext.Users
                        .Where(u => u.Workspace!.Name.StartsWith(_seededPrefix))
                        .ExecuteDeleteAsync();

                    await dbContext.Workspaces
                        .Where(w => w.Name.StartsWith(_seededPrefix))
                        .ExecuteDeleteAsync();
                }
            }
            finally
            {
                await _testContext.DisposeAsync();
            }
        }
    }

    [Fact]
    public async Task SqlServer_TieGroupPulls_LiveTrace_ShouldValidateInTlc()
    {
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
        var tieIds = new[] { Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid() };
        var sentinelId = Guid.NewGuid();
        var trackedIds = new HashSet<Guid>(tieIds) { sentinelId };

        await SeedPreciseWorkspacesAsync(state.WorkspaceNamePrefix, tieIds, tieTimestamp, sentinelId, sentinelTimestamp);

        var clients = new Dictionary<string, TlaTraceClientProfile>(StringComparer.Ordinal)
        {
            ["reader"] = new(["Read"], Pull: true),
        };

        using var recorder = new TlaTraceRecorder(
            "sqlserver-tie-group-pulls",
            nameof(PreciseDocument),
            clients,
            _ => "reader",
            doc => doc.Id.ToString("D"),
            documentIdFilter: trackedIds.Contains);

        foreach (var id in tieIds)
        {
            recorder.AddInitialDocument(new TlaTraceDocumentSeed(id, tieTimestamp, false, [], id.ToString("D")));
        }

        recorder.AddInitialDocument(new TlaTraceDocumentSeed(sentinelId, sentinelTimestamp, false, [], sentinelId.ToString("D")));
        recorder.SetInitialCheckpoint("reader", null);

        PullCheckpoint? currentCheckpoint = null;
        var delivered = new List<Guid>();
        for (var i = 0; i < 6; i++)
        {
            var page = await PullPrecisePageAsync(currentCheckpoint, limit: 1);
            if (page.DocumentIds.Count == 0)
            {
                break;
            }

            delivered.AddRange(page.DocumentIds);
            currentCheckpoint = page.Checkpoint;
        }

        delivered.Should().HaveCount(4);
        recorder.ObservedPullEvents.Should().Be(5);

        await ValidateRecordedTraceAsync(recorder);
    }

    [Fact]
    public async Task SqlServer_PushAuthBoundaries_LiveTrace_ShouldValidateInTlc()
    {
        var spyState = new WorkspaceServiceSpyState();
        _testContext = new TestScenarioBuilder()
            .WithAuthorization()
            .ConfigureServices(services =>
            {
                services.AddSingleton(spyState);
                services.AddScoped<WorkspaceService>();
                services.RemoveAll<IDocumentService<ReplicatedWorkspace>>();
                services.AddScoped<IDocumentService<ReplicatedWorkspace>>(sp =>
                    new SpyWorkspaceService(
                        sp.GetRequiredService<WorkspaceService>(),
                        sp.GetRequiredService<WorkspaceServiceSpyState>()));
            })
            .ConfigureReplicatedDocument<ReplicatedWorkspace>(options => options.Security
                .RequirePolicyToRead("IsWorkspaceAdmin")
                .RequirePolicyToCreate("IsWorkspaceAdmin")
                .RequirePolicyToUpdate("IsSystemAdmin")
                .RequirePolicyToDelete("IsSystemAdmin"))
            .Build();

        var prefix = $"tla-auth-{Guid.NewGuid():N}"[..16];
        _seededPrefix = prefix;
        var existingWorkspace = await SeedWorkspaceWithTopicAsync(prefix);
        var standardUser = await _testContext.CreateUserAsync(existingWorkspace, UserRole.StandardUser, _testContext.CancellationToken);
        var workspaceAdmin = await _testContext.CreateUserAsync(existingWorkspace, UserRole.WorkspaceAdmin, _testContext.CancellationToken);

        await using var verifyScope = _testContext.Factory.Services.CreateAsyncScope();
        var dbContext = verifyScope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        var dbExisting = await dbContext.Workspaces
            .AsNoTracking()
            .Include(w => w.Topics)
            .SingleAsync(w => w.Id == existingWorkspace.Id, _testContext.CancellationToken);

        var existingDocId = dbExisting.ReplicatedDocumentId;
        var newDocId = Provider.Sql.Create();
        var trackedIds = new HashSet<Guid> { existingDocId, newDocId };
        var existingTopics = dbExisting.Topics.ConvertAll(t => t.Name);
        existingTopics.Should().NotBeEmpty("ReplicatedDocument requires at least one topic");

        var clients = new Dictionary<string, TlaTraceClientProfile>(StringComparer.Ordinal)
        {
            ["unauth"] = new([]),
            ["creator"] = new(["Read", "Create"]),
        };

        using var recorder = new TlaTraceRecorder(
            "sqlserver-push-auth-boundaries",
            nameof(ReplicatedWorkspace),
            clients,
            principal =>
            {
                var email = principal?.FindFirst(ClaimTypes.Email)?.Value
                            ?? principal?.FindFirst(JwtRegisteredClaimNames.Email)?.Value;
                if (string.Equals(email, standardUser.Email, StringComparison.OrdinalIgnoreCase))
                {
                    return "unauth";
                }

                return "creator";
            },
            doc => ((ReplicatedWorkspace)doc).Name,
            useSqlServerCommitTimestamps: true,
            documentIdFilter: trackedIds.Contains);

        spyState.OnDocumentRead = recorder.RecordServiceDocumentRead;
        spyState.OnStagedWrite = recorder.RecordServiceStagedWrite;

        recorder.AddInitialDocument(new TlaTraceDocumentSeed(
            existingDocId,
            dbExisting.UpdatedAt,
            dbExisting.IsDeleted,
            existingTopics,
            dbExisting.Name));

        // 1. StandardUser lacks Read policy -> denied before categorize (0 disclosures).
        var readDenied = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = new
                    {
                        id = existingDocId,
                        name = $"probe-{Guid.NewGuid():N}"[..20],
                        updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                        isDeleted = false,
                        topics = existingTopics,
                    },
                },
            ],
            bearerToken: standardUser.JwtAccessToken);
        readDenied.PayloadErrorCount.Should().Be(1);
        readDenied.Conflicts.Should().BeEmpty();
        spyState.ReadCallCount.Should().Be(0, "read-denied push must not query stored SQL Server documents");

        // 2. WorkspaceAdmin has Read + Create, lacks Delete -> mixed batch [Create(newDocId), SoftDelete(existingDocId)] denied upfront.
        var writeDenied = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = new
                    {
                        id = newDocId,
                        name = $"new-{Guid.NewGuid():N}"[..20],
                        updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                        isDeleted = false,
                        topics = new[] { newDocId.ToString("D") },
                    },
                },
                new
                {
                    assumedMasterState = new
                    {
                        id = existingDocId,
                        name = dbExisting.Name,
                        updatedAt = dbExisting.UpdatedAt.ToUniversalTime().ToString("O"),
                        isDeleted = dbExisting.IsDeleted,
                        topics = existingTopics,
                    },
                    newDocumentState = new
                    {
                        id = existingDocId,
                        name = dbExisting.Name,
                        updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                        isDeleted = true,
                        topics = existingTopics,
                    },
                },
            ],
            bearerToken: workspaceAdmin.JwtAccessToken);
        writeDenied.PayloadErrorCount.Should().Be(1);
        writeDenied.Conflicts.Should().BeEmpty();

        spyState.MutatingCallCount.Should().Be(0, "neither denied push may invoke any mutating SQL Server service method");
        recorder.ObservedPushAuthFailedEvents.Should().Be(2);
        recorder.ObservedPushCategorizedEvents.Should().Be(1);
        recorder.ObservedPushAppliedEvents.Should().Be(0);
        recorder.ObservedSqlServerCommittedEvents.Should().Be(0);

        await ValidateRecordedTraceAsync(recorder);
    }

    [Fact]
    public async Task SqlServer_ToctouBarrierRace_LiveTrace_ShouldValidateInTlc()
    {
        var coordinator = new TraceTwoPartyRaceCoordinator();
        _testContext = new TestScenarioBuilder()
            .WithAuthorization()
            .ConfigureServices(services =>
            {
                services.AddSingleton(coordinator);
                services.AddScoped<WorkspaceService>();
                services.RemoveAll<IDocumentService<ReplicatedWorkspace>>();
                services.AddScoped<IDocumentService<ReplicatedWorkspace>>(sp =>
                    new SynchronizedTraceWorkspaceService(
                        sp.GetRequiredService<WorkspaceService>(),
                        sp.GetRequiredService<TraceTwoPartyRaceCoordinator>()));
            })
            .Build();

        var seedWorkspace = await _testContext.CreateWorkspaceAsync(_testContext.CancellationToken);
        var writerAUser = await _testContext.CreateUserAsync(seedWorkspace, UserRole.SystemAdmin, _testContext.CancellationToken);
        var writerBUser = await _testContext.CreateUserAsync(seedWorkspace, UserRole.SystemAdmin, _testContext.CancellationToken);

        var (initialWorkspace, _) = await _testContext.HttpClient.CreateWorkspaceAsync(
            _testContext.CancellationToken,
            writerAUser.JwtAccessToken);
        var workspaceId = initialWorkspace.Id!.Value;

        await using var seedScope = _testContext.Factory.Services.CreateAsyncScope();
        var seedDb = seedScope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        var dbInitial = await seedDb.Workspaces
            .AsNoTracking()
            .Include(w => w.Topics)
            .SingleAsync(w => w.ReplicatedDocumentId == workspaceId, _testContext.CancellationToken);
        var topics = dbInitial.Topics.ConvertAll(t => t.Name);

        var clients = new Dictionary<string, TlaTraceClientProfile>(StringComparer.Ordinal)
        {
            ["writerA"] = new(["Read", "Create", "Update", "Delete"], Pull: true),
            ["writerB"] = new(["Read", "Create", "Update", "Delete"], Pull: true),
        };

        using var recorder = new TlaTraceRecorder(
            "sqlserver-toctou-barrier-race",
            nameof(ReplicatedWorkspace),
            clients,
            principal =>
            {
                var email = principal?.FindFirst(ClaimTypes.Email)?.Value
                            ?? principal?.FindFirst(JwtRegisteredClaimNames.Email)?.Value;
                return string.Equals(email, writerBUser.Email, StringComparison.OrdinalIgnoreCase)
                    ? "writerB"
                    : "writerA";
            },
            doc => ((ReplicatedWorkspace)doc).Name,
            useSqlServerCommitTimestamps: true,
            documentIdFilter: id => id == workspaceId);

        recorder.AddInitialDocument(new TlaTraceDocumentSeed(
            workspaceId,
            dbInitial.UpdatedAt,
            dbInitial.IsDeleted,
            topics,
            dbInitial.Name));
        recorder.SetInitialCheckpoint("writerA", new TlaTraceCheckpointSeed(workspaceId, dbInitial.UpdatedAt));
        recorder.SetInitialCheckpoint("writerB", new TlaTraceCheckpointSeed(workspaceId, dbInitial.UpdatedAt));

        var initialMaster = new
        {
            id = workspaceId,
            name = dbInitial.Name,
            updatedAt = dbInitial.UpdatedAt.ToUniversalTime().ToString("O"),
            isDeleted = dbInitial.IsDeleted,
            topics,
        };

        var nameA = $"win-{Guid.NewGuid():N}"[..24];
        var nameB = $"lose-{Guid.NewGuid():N}"[..24];
        coordinator.ArmForDocument(workspaceId);

        var pushATask = PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = initialMaster,
                    newDocumentState = new
                    {
                        id = workspaceId,
                        name = nameA,
                        updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                        isDeleted = false,
                        topics,
                    },
                },
            ],
            bearerToken: writerAUser.JwtAccessToken);

        var pushBTask = PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = initialMaster,
                    newDocumentState = new
                    {
                        id = workspaceId,
                        name = nameB,
                        updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                        isDeleted = false,
                        topics,
                    },
                },
            ],
            bearerToken: writerBUser.JwtAccessToken);

        var results = await Task.WhenAll(pushATask, pushBTask);
        coordinator.Disarm();

        var winningIndex = results[0].Conflicts.Count == 0 ? 0 : 1;
        var losingIndex = 1 - winningIndex;
        var losingToken = losingIndex == 0 ? writerAUser.JwtAccessToken : writerBUser.JwtAccessToken;
        var conflictDoc = results[losingIndex].Conflicts.Should().ContainSingle().Subject;

        // Losing writer retries cleanly against the returned winning conflict document.
        var mergedName = $"merged-{Guid.NewGuid():N}"[..24];
        var retryResult = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = new
                    {
                        id = conflictDoc.Id,
                        name = conflictDoc.Name,
                        updatedAt = conflictDoc.UpdatedAtRaw,
                        isDeleted = conflictDoc.IsDeleted,
                        topics = conflictDoc.Topics,
                    },
                    newDocumentState = new
                    {
                        id = conflictDoc.Id,
                        name = mergedName,
                        updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                        isDeleted = false,
                        topics = conflictDoc.Topics,
                    },
                },
            ],
            bearerToken: losingToken);
        retryResult.Conflicts.Should().BeEmpty();

        recorder.ObservedSqlServerCommittedEvents.Should().Be(2);
        recorder.ObservedSqlServerRolledBackEvents.Should().Be(1);
        recorder.ObservedPushConcurrencyConflictEvents.Should().Be(1);

        await ValidateRecordedTraceAsync(recorder);
    }

    [Fact]
    public async Task SqlServer_RcsiMinActiveRowVersionVisibility_LiveTrace_ShouldValidateInTlc()
    {
        _testContext = new TestScenarioBuilder().Build();

        var (doc1, _) = await _testContext.HttpClient.CreateWorkspaceAsync(_testContext.CancellationToken);
        var (doc2, _) = await _testContext.HttpClient.CreateWorkspaceAsync(_testContext.CancellationToken);
        var doc1Id = doc1.Id!.Value;
        var doc2Id = doc2.Id!.Value;
        var targetIds = new[] { doc1Id, doc2Id };
        var trackedIds = new HashSet<Guid>(targetIds);

        await using var seedScope = _testContext.Factory.Services.CreateAsyncScope();
        var seedDb = seedScope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        var dbDocs = await seedDb.Workspaces
            .AsNoTracking()
            .Include(w => w.Topics)
            .Where(w => targetIds.Contains(w.ReplicatedDocumentId))
            .ToDictionaryAsync(w => w.ReplicatedDocumentId, _testContext.CancellationToken);

        var dbDoc1 = dbDocs[doc1Id];
        var dbDoc2 = dbDocs[doc2Id];
        var doc1Topics = dbDoc1.Topics.ConvertAll(t => t.Name);
        var doc2Topics = dbDoc2.Topics.ConvertAll(t => t.Name);

        var clients = new Dictionary<string, TlaTraceClientProfile>(StringComparer.Ordinal)
        {
            ["reader"] = new(["Read", "Create", "Update", "Delete"], Pull: true),
        };

        using var recorder = new TlaTraceRecorder(
            "sqlserver-rcsi-visibility",
            nameof(ReplicatedWorkspace),
            clients,
            _ => "reader",
            doc => ((ReplicatedWorkspace)doc).Name,
            useSqlServerCommitTimestamps: true,
            documentIdFilter: trackedIds.Contains);

        recorder.AddInitialDocument(new TlaTraceDocumentSeed(doc1Id, dbDoc1.UpdatedAt, dbDoc1.IsDeleted, doc1Topics, dbDoc1.Name));
        recorder.AddInitialDocument(new TlaTraceDocumentSeed(doc2Id, dbDoc2.UpdatedAt, dbDoc2.IsDeleted, doc2Topics, dbDoc2.Name));
        recorder.SetInitialCheckpoint("reader", null);

        var baselinePull = await PullWorkspacesByIdsAsync(targetIds, checkpoint: null, limit: 10);
        baselinePull.Documents.Should().HaveCount(2);
        var baselineCheckpoint = baselinePull.Checkpoint;

        var doc1UpdatedName = $"tx1-{Guid.NewGuid():N}"[..24];
        var doc2UpdatedName = $"tx2-{Guid.NewGuid():N}"[..24];

        var connectionString = Environment.GetEnvironmentVariable(ConfigKeys.DbConnectionString)
                               ?? throw new InvalidOperationException($"The '{ConfigKeys.DbConnectionString}' env variable must be set.");

        await using var tx1Connection = new SqlConnection(connectionString);
        await tx1Connection.OpenAsync(_testContext.CancellationToken);
        await using var tx1 = (SqlTransaction)await tx1Connection.BeginTransactionAsync(
            IsolationLevel.ReadCommitted,
            _testContext.CancellationToken);

        DateTimeOffset tx1StampedTs;
        await using (var updateCmd = tx1Connection.CreateCommand())
        {
            updateCmd.Transaction = tx1;
            updateCmd.CommandText = """
                UPDATE [dbo].[Workspaces]
                SET [Name] = @name, [UpdatedAt] = SYSDATETIMEOFFSET()
                OUTPUT INSERTED.[UpdatedAt]
                WHERE [ReplicatedDocumentId] = @docId;
                """;
            updateCmd.Parameters.Add(new SqlParameter("@name", SqlDbType.NVarChar, 30) { Value = doc1UpdatedName });
            updateCmd.Parameters.Add(new SqlParameter("@docId", SqlDbType.UniqueIdentifier) { Value = doc1Id });
            var rawTs = await updateCmd.ExecuteScalarAsync(_testContext.CancellationToken);
            tx1StampedTs = (DateTimeOffset)rawTs!;
        }

        recorder.RecordUncommittedTxBegin(doc1Id, tx1StampedTs);

        await Task.Delay(50, _testContext.CancellationToken);

        var doc2Push = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = new
                    {
                        id = doc2Id,
                        name = dbDoc2.Name,
                        updatedAt = dbDoc2.UpdatedAt.ToUniversalTime().ToString("O"),
                        isDeleted = dbDoc2.IsDeleted,
                        topics = doc2Topics,
                    },
                    newDocumentState = new
                    {
                        id = doc2Id,
                        name = doc2UpdatedName,
                        updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                        isDeleted = false,
                        topics = doc2Topics,
                    },
                },
            ]);
        doc2Push.Conflicts.Should().BeEmpty();

        var pullWhileTx1Open = await PullWorkspacesByIdsAsync(targetIds, baselineCheckpoint, limit: 10);
        pullWhileTx1Open.Documents.Should().BeEmpty();

        await tx1.CommitAsync(_testContext.CancellationToken);
        recorder.RecordUncommittedTxCommit(doc1Id, doc1UpdatedName, false, doc1Topics);

        var pullAfterTx1Commit = await PullWorkspacesByIdsAsync(targetIds, baselineCheckpoint, limit: 10);
        pullAfterTx1Commit.Documents.Should().HaveCount(2);

        var caughtUpPull = await PullWorkspacesByIdsAsync(targetIds, pullAfterTx1Commit.Checkpoint, limit: 10);
        caughtUpPull.Documents.Should().BeEmpty();

        recorder.ObservedPullEvents.Should().Be(4);
        recorder.ObservedSqlServerCommittedEvents.Should().Be(1);

        await ValidateRecordedTraceAsync(recorder);
    }

    [Fact]
    public async Task SqlServer_TopicFilteredRedisSubscriptions_LiveTrace_ShouldValidateInTlc()
    {
        _testContext = new TestScenarioBuilder()
            .WithAuthorization()
            .Build();

        var seedWorkspace = await _testContext.CreateWorkspaceAsync(_testContext.CancellationToken);
        var writerUser = await _testContext.CreateUserAsync(seedWorkspace, UserRole.SystemAdmin, _testContext.CancellationToken);
        var subT1User = await _testContext.CreateUserAsync(seedWorkspace, UserRole.StandardUser, _testContext.CancellationToken);
        var subT2User = await _testContext.CreateUserAsync(seedWorkspace, UserRole.StandardUser, _testContext.CancellationToken);

        var topic1 = $"t1-{Guid.NewGuid():N}"[..16];
        var topic2 = $"t2-{Guid.NewGuid():N}"[..16];
        var doc1Id = Provider.Sql.Create();
        var doc2Id = Provider.Sql.Create();
        var trackedIds = new HashSet<Guid> { doc1Id, doc2Id };

        var clients = new Dictionary<string, TlaTraceClientProfile>(StringComparer.Ordinal)
        {
            ["writer"] = new(["Read", "Create", "Update", "Delete"]),
            ["subT1"] = new(["Read"], Subscriber: true, SubTopics: [topic1], SubUnfiltered: false),
            ["subT2"] = new(["Read"], Subscriber: true, SubTopics: [topic2], SubUnfiltered: false),
        };

        using var recorder = new TlaTraceRecorder(
            "sqlserver-redis-topic-subscriptions",
            nameof(ReplicatedWorkspace),
            clients,
            principal =>
            {
                var email = principal?.FindFirst(ClaimTypes.Email)?.Value
                            ?? principal?.FindFirst(JwtRegisteredClaimNames.Email)?.Value;
                if (string.Equals(email, subT1User.Email, StringComparison.OrdinalIgnoreCase))
                {
                    return "subT1";
                }

                if (string.Equals(email, subT2User.Email, StringComparison.OrdinalIgnoreCase))
                {
                    return "subT2";
                }

                return "writer";
            },
            doc => ((ReplicatedWorkspace)doc).Name,
            useSqlServerCommitTimestamps: true,
            documentIdFilter: trackedIds.Contains);

        await using var clientT1 = await _testContext.Factory.CreateGraphQLSubscriptionClientAsync(
            _testContext.CancellationToken,
            bearerToken: subT1User.JwtAccessToken);
        await using var clientT2 = await _testContext.Factory.CreateGraphQLSubscriptionClientAsync(
            _testContext.CancellationToken,
            bearerToken: subT2User.JwtAccessToken);

        var subQueryT1 = new SubscriptionQueryBuilderGql().WithStreamWorkspace(
            new WorkspacePullBulkQueryBuilderGql()
                .WithDocuments(new WorkspaceQueryBuilderGql().WithAllFields())
                .WithCheckpoint(new CheckpointQueryBuilderGql().WithAllFields()),
            topics: new[] { topic1 }).Build();
        var subQueryT2 = new SubscriptionQueryBuilderGql().WithStreamWorkspace(
            new WorkspacePullBulkQueryBuilderGql()
                .WithDocuments(new WorkspaceQueryBuilderGql().WithAllFields())
                .WithCheckpoint(new CheckpointQueryBuilderGql().WithAllFields()),
            topics: new[] { topic2 }).Build();

        using var subCts = CancellationTokenSource.CreateLinkedTokenSource(_testContext.CancellationToken);
        subCts.CancelAfter(TimeSpan.FromSeconds(10));

        var recvT1Task = ReceiveFirstEventAsync(clientT1, subQueryT1, subCts.Token);
        var recvT2Task = ReceiveFirstEventAsync(clientT2, subQueryT2, subCts.Token);

        await Task.Delay(1000, _testContext.CancellationToken);

        var push1 = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = new
                    {
                        id = doc1Id,
                        name = $"sub1-{Guid.NewGuid():N}"[..20],
                        updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                        isDeleted = false,
                        topics = new[] { topic1 },
                    },
                },
            ],
            bearerToken: writerUser.JwtAccessToken);
        push1.Conflicts.Should().BeEmpty();

        var push2 = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = new
                    {
                        id = doc2Id,
                        name = $"sub2-{Guid.NewGuid():N}"[..20],
                        updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                        isDeleted = false,
                        topics = new[] { topic2 },
                    },
                },
            ],
            bearerToken: writerUser.JwtAccessToken);
        push2.Conflicts.Should().BeEmpty();

        var msgT1 = await recvT1Task;
        var msgT2 = await recvT2Task;

        msgT1.Should().Contain(doc1Id.ToString("D"));
        msgT1.Should().NotContain(doc2Id.ToString("D"));
        msgT2.Should().Contain(doc2Id.ToString("D"));
        msgT2.Should().NotContain(doc1Id.ToString("D"));

        recorder.ObservedSqlServerCommittedEvents.Should().Be(2);
        recorder.ObservedSubscriptionDeliveredEvents.Should().Be(2);

        await ValidateRecordedTraceAsync(recorder);
    }

    [Fact]
    public async Task SqlServer_Diagnostics_ShouldSnapshotImmutableTopics_AndEmitRolledBackOnMissingEntityPush()
    {
        var sync = new object();
        var topicDocId = Provider.Sql.Create();
        var nullTopicsDocId = Provider.Sql.Create();
        var missingDocId = Provider.Sql.Create();
        var trackedIds = new HashSet<Guid> { topicDocId, nullTopicsDocId, missingDocId };

        var eventOrder = new List<string>();
        var mutatingPublisher = new MutatingEventPublisher(sync, trackedIds, eventOrder);
        _testContext = new TestScenarioBuilder()
            .ConfigureServices(services =>
            {
                services.RemoveAll<IEventPublisher>();
                services.AddSingleton<IEventPublisher>(mutatingPublisher);
                services.RemoveAll<IDocumentService<ReplicatedWorkspace>>();
                services.AddScoped<IDocumentService<ReplicatedWorkspace>, NullableTopicsWorkspaceService>();
            })
            .Build();

        var prefix = $"tla-diag-{Guid.NewGuid():N}"[..16];
        _seededPrefix = prefix;
        var originalTopic = $"t-{Guid.NewGuid():N}"[..16];

        var sqlCommittedEvents = new List<SqlServerPushCommittedEvent>();
        var sqlRolledBackEvents = new List<SqlServerPushRolledBackEvent>();
        var coreCommittedEvents = new List<ReplicationPushCommittedEvent>();
        var listenerSubscriptions = new List<IDisposable>();

        using var gate = await DiagnosticListenerTestGate.EnterAsync(_testContext.CancellationToken);
        using var allSub = DiagnosticListener.AllListeners.Subscribe(
            new CallbackObserver<DiagnosticListener>(listener =>
            {
                if (!string.Equals(listener.Name, ReplicationDiagnostics.ListenerName, StringComparison.Ordinal) &&
                    !string.Equals(listener.Name, SqlServerReplicationDiagnostics.ListenerName, StringComparison.Ordinal))
                {
                    return;
                }

                listenerSubscriptions.Add(listener.Subscribe(
                    new CallbackObserver<KeyValuePair<string, object?>>(pair =>
                    {
                        lock (sync)
                        {
                            switch (pair.Value)
                            {
                                case SqlServerPushCommittedEvent sqlCommitted
                                    when string.Equals(sqlCommitted.DocumentType, nameof(ReplicatedWorkspace), StringComparison.Ordinal) &&
                                         sqlCommitted.Documents.Any(d => trackedIds.Contains(d.Id)):
                                    sqlCommittedEvents.Add(sqlCommitted);
                                    eventOrder.Add("SqlServerPushCommitted");
                                    break;
                                case SqlServerPushRolledBackEvent sqlRolledBack
                                    when string.Equals(sqlRolledBack.DocumentType, nameof(ReplicatedWorkspace), StringComparison.Ordinal) &&
                                         sqlRolledBack.ConflictingDocumentIds.Any(trackedIds.Contains):
                                    sqlRolledBackEvents.Add(sqlRolledBack);
                                    eventOrder.Add("SqlServerPushRolledBack");
                                    break;
                                case ReplicationPushCommittedEvent coreCommitted
                                    when string.Equals(coreCommitted.DocumentType, nameof(ReplicatedWorkspace), StringComparison.Ordinal) &&
                                         coreCommitted.Creates.Concat(coreCommitted.Updates).Any(d => trackedIds.Contains(d.Id)):
                                    coreCommittedEvents.Add(coreCommitted);
                                    eventOrder.Add("ReplicationPushCommitted");
                                    break;
                            }
                        }
                    })));
            }));

        try
        {
            var topicPush = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = new
                    {
                        id = topicDocId,
                        name = $"{prefix}-topics",
                        updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                        isDeleted = false,
                        topics = new[] { originalTopic },
                    },
                },
            ]);
            topicPush.Conflicts.Should().BeEmpty();
            topicPush.PayloadErrorCount.Should().Be(0);

            var topicCommitted = sqlCommittedEvents.Should().ContainSingle().Subject;
            ((IList<SqlServerCommittedDocumentSnapshot>)topicCommitted.Documents).IsReadOnly.Should().BeTrue();
            var topicSnap = topicCommitted.Documents.Should().ContainSingle(d => d.Id == topicDocId).Subject;
            topicSnap.Topics.Should().NotBeNull();
            ((IList<string>)topicSnap.Topics!).IsReadOnly.Should().BeTrue();
            topicSnap.Topics.Should().Equal(originalTopic);
            topicSnap.Document.Topics.Should().Contain("mutated-by-publisher");

            eventOrder.Should().ContainInOrder("SqlServerPushCommitted", "EventPublisher", "ReplicationPushCommitted");

            var nullTopicsPush = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = new
                    {
                        id = nullTopicsDocId,
                        name = $"{prefix}-notopics",
                        updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                        isDeleted = false,
                        topics = (string[]?)null,
                    },
                },
            ]);
            nullTopicsPush.Conflicts.Should().BeEmpty();
            nullTopicsPush.PayloadErrorCount.Should().Be(0);

            sqlCommittedEvents.Should().HaveCount(2);
            var nullTopicsSnap = sqlCommittedEvents[1].Documents.Should().ContainSingle(d => d.Id == nullTopicsDocId).Subject;
            nullTopicsSnap.Topics.Should().BeNull();

            var coreCommittedCountBeforeRollback = coreCommittedEvents.Count;
            var sqlCommittedCountBeforeRollback = sqlCommittedEvents.Count;

            await using var scope = _testContext.Factory.Services.CreateAsyncScope();
            var service = scope.ServiceProvider.GetRequiredService<IDocumentService<ReplicatedWorkspace>>();
            var missingDoc = new ReplicatedWorkspace
            {
                Id = missingDocId,
                Name = $"{prefix}-missing",
                UpdatedAt = DateTimeOffset.UtcNow,
                IsDeleted = false,
                Topics = [originalTopic],
            };

            Func<Task<List<ReplicatedWorkspace>>> missingPush = () => service.ExecutePushAsync(
                async ct =>
                {
                    await service.UpdateDocumentAsync(missingDoc, ct);
                    return [];
                },
                _testContext.CancellationToken);

            var concurrencyEx = await missingPush.Should().ThrowAsync<DocumentConcurrencyException>();
            concurrencyEx.Which.ConflictingDocumentIds.Should().ContainSingle().Which.Should().Be(missingDocId);

            var rolledBack = sqlRolledBackEvents.Should().ContainSingle().Subject;
            ((IList<Guid>)rolledBack.ConflictingDocumentIds).IsReadOnly.Should().BeTrue();
            rolledBack.ConflictingDocumentIds.Should().Equal(missingDocId);
            rolledBack.FailureType.Should().Be(nameof(DocumentConcurrencyException));
            coreCommittedEvents.Should().HaveCount(coreCommittedCountBeforeRollback);
            sqlCommittedEvents.Should().HaveCount(sqlCommittedCountBeforeRollback);
        }
        finally
        {
            foreach (var sub in listenerSubscriptions)
            {
                sub.Dispose();
            }
        }
    }

    private static async Task<string> ReceiveFirstEventAsync(
        GraphQLSubscriptionClient client,
        string subscriptionQuery,
        CancellationToken cancellationToken)
    {
        await foreach (var response in client.SubscribeAndCollectAsync<JsonElement>(subscriptionQuery, cancellationToken))
        {
            return response.GetRawText();
        }

        throw new InvalidOperationException("Subscription ended before delivering any event.");
    }

    private async Task ValidateRecordedTraceAsync(TlaTraceRecorder recorder)
    {
        var traceDir = IOPath.Combine(IOPath.GetTempPath(), $"rxdb-sql-traces-{Guid.NewGuid():N}");
        Directory.CreateDirectory(traceDir);
        try
        {
            var path = await recorder.WriteNdjsonAsync(traceDir, _testContext!.CancellationToken);
            await TlaTraceValidatorRunner.ValidateTraceAsync(path, cancellationToken: _testContext.CancellationToken);
        }
        finally
        {
            if (Directory.Exists(traceDir))
            {
                Directory.Delete(traceDir, recursive: true);
            }
        }
    }

    private async Task<Workspace> SeedWorkspaceWithTopicAsync(string prefix)
    {
        var workspace = new Workspace
        {
            Id = Provider.Sql.Create(),
            ReplicatedDocumentId = Guid.NewGuid(),
            Name = $"{prefix}-{Guid.NewGuid():N}"[..24],
            UpdatedAt = DateTimeOffset.UtcNow,
            IsDeleted = false,
            Topics = [new Topic { Name = $"topic-{Guid.NewGuid():N}"[..18] }],
        };

        await using var scope = _testContext!.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        await dbContext.Workspaces.AddAsync(workspace, _testContext.CancellationToken);
        await dbContext.SaveChangesAsync(_testContext.CancellationToken);
        return workspace;
    }

    private async Task SeedPreciseWorkspacesAsync(
        string prefix,
        Guid[] tieIds,
        DateTimeOffset tieTimestamp,
        Guid sentinelId,
        DateTimeOffset sentinelTimestamp)
    {
        await using var scope = _testContext!.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();

        var idx = 0;
        foreach (var id in tieIds)
        {
            dbContext.Workspaces.Add(new Workspace
            {
                Id = Provider.Sql.Create(),
                ReplicatedDocumentId = id,
                Name = $"{prefix}t{idx++}",
                UpdatedAt = tieTimestamp,
                IsDeleted = false,
                Topics = [],
            });
        }

        dbContext.Workspaces.Add(new Workspace
        {
            Id = Provider.Sql.Create(),
            ReplicatedDocumentId = sentinelId,
            Name = $"{prefix}s",
            UpdatedAt = sentinelTimestamp,
            IsDeleted = false,
            Topics = [],
        });

        await dbContext.SaveChangesAsync(_testContext.CancellationToken);
    }

    private async Task<PrecisePullOutcome> PullPrecisePageAsync(PullCheckpoint? checkpoint, int limit)
    {
        var context = _testContext!;
        object? checkpointVar = checkpoint is null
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
                variables = new { checkpoint = checkpointVar, limit },
            },
            context.CancellationToken);

        var rawBody = await response.Content.ReadAsStringAsync(context.CancellationToken);
        response.IsSuccessStatusCode.Should().BeTrue(rawBody);

        using var json = JsonDocument.Parse(rawBody);
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(rawBody);

        var pull = json.RootElement.GetProperty("data").GetProperty("pullPreciseDocument");
        var docIds = pull.GetProperty("documents")
            .EnumerateArray()
            .Select(d => d.GetProperty("id").GetGuid())
            .ToList();

        var cp = pull.GetProperty("checkpoint");
        var lastIdRaw = cp.GetProperty("lastDocumentId").GetString();
        var updatedAtRaw = cp.GetProperty("updatedAt").GetString();
        return new PrecisePullOutcome(
            docIds,
            new PullCheckpoint(
                string.IsNullOrEmpty(lastIdRaw) ? null : Guid.Parse(lastIdRaw),
                updatedAtRaw));
    }

    private async Task<PushOutcome> PostPushWorkspaceAsync(
        IReadOnlyList<object?> pushRows,
        string? bearerToken = null)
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

        if (!string.IsNullOrWhiteSpace(bearerToken))
        {
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", bearerToken);
        }

        using var response = await context.HttpClient.SendAsync(request, context.CancellationToken);
        var rawBody = await response.Content.ReadAsStringAsync(context.CancellationToken);
        response.IsSuccessStatusCode.Should().BeTrue($"HTTP {(int)response.StatusCode}: {rawBody}");

        using var json = JsonDocument.Parse(rawBody);
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(rawBody);

        var payload = json.RootElement.GetProperty("data").GetProperty("pushWorkspace");
        var payloadErrorCount = payload.TryGetProperty("errors", out var payloadErrors) && payloadErrors.ValueKind == JsonValueKind.Array
            ? payloadErrors.GetArrayLength()
            : 0;
        var conflicts = payload.GetProperty("workspace")
            .EnumerateArray()
            .Select(ParseWorkspace)
            .ToList();

        return new PushOutcome(payloadErrorCount, conflicts);
    }

    private async Task<PullOutcome> PullWorkspacesByIdsAsync(
        IReadOnlyList<Guid> ids,
        PullCheckpoint? checkpoint,
        int limit)
    {
        var context = _testContext!;
        object? checkpointVar = checkpoint is null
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
                query = PullWorkspacesByIdsQuery,
                variables = new
                {
                    checkpoint = checkpointVar,
                    limit,
                    ids = ids.Select(id => id.ToString("D")).ToArray(),
                },
            },
            context.CancellationToken);

        var rawBody = await response.Content.ReadAsStringAsync(context.CancellationToken);
        response.IsSuccessStatusCode.Should().BeTrue(rawBody);

        using var json = JsonDocument.Parse(rawBody);
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(rawBody);

        var pull = json.RootElement.GetProperty("data").GetProperty("pullWorkspace");
        var docs = pull.GetProperty("documents").EnumerateArray().Select(ParseWorkspace).ToList();
        var cp = pull.GetProperty("checkpoint");
        var lastIdRaw = cp.GetProperty("lastDocumentId").GetString();
        var updatedAtRaw = cp.GetProperty("updatedAt").GetString();

        return new PullOutcome(
            docs,
            new PullCheckpoint(
                string.IsNullOrEmpty(lastIdRaw) ? null : Guid.Parse(lastIdRaw),
                updatedAtRaw));
    }

    private static WorkspaceSnapshot ParseWorkspace(JsonElement element)
    {
        var topics = new List<string>();
        if (element.TryGetProperty("topics", out var topicsElement) && topicsElement.ValueKind == JsonValueKind.Array)
        {
            foreach (var topic in topicsElement.EnumerateArray())
            {
                topics.Add(topic.GetString()!);
            }
        }

        return new WorkspaceSnapshot(
            element.GetProperty("id").GetGuid(),
            element.GetProperty("name").GetString()!,
            element.GetProperty("updatedAt").GetString()!,
            element.GetProperty("isDeleted").GetBoolean(),
            topics);
    }

    private sealed record WorkspaceSnapshot(
        Guid Id,
        string Name,
        string UpdatedAtRaw,
        bool IsDeleted,
        IReadOnlyList<string> Topics);

    private sealed record PushOutcome(int PayloadErrorCount, IReadOnlyList<WorkspaceSnapshot> Conflicts);

    private sealed record PullCheckpoint(Guid? LastDocumentId, string? UpdatedAtRaw);

    private sealed record PullOutcome(IReadOnlyList<WorkspaceSnapshot> Documents, PullCheckpoint Checkpoint);

    private sealed record PrecisePullOutcome(IReadOnlyList<Guid> DocumentIds, PullCheckpoint Checkpoint);

    private sealed class TraceTwoPartyRaceCoordinator
    {
        private readonly TaskCompletionSource _bothRead = new(TaskCreationOptions.RunContinuationsAsynchronously);
        private readonly TaskCompletionSource _bothCategorized = new(TaskCreationOptions.RunContinuationsAsynchronously);
        private readonly TaskCompletionSource _firstWriterFinished = new(TaskCreationOptions.RunContinuationsAsynchronously);
        private Guid? _targetDocumentId;
        private int _readCount;
        private int _categorizedCount;
        private int _firstWriterClaimed;

        public void ArmForDocument(Guid documentId)
        {
            _targetDocumentId = documentId;
        }

        public void Disarm()
        {
            _targetDocumentId = null;
            _bothRead.TrySetResult();
            _bothCategorized.TrySetResult();
            _firstWriterFinished.TrySetResult();
        }

        public bool IsTarget(Guid documentId) => _targetDocumentId == documentId;

        public async Task<int> ArriveAfterGetDocumentByIdAsync(Guid documentId, CancellationToken cancellationToken)
        {
            if (_targetDocumentId != documentId)
            {
                return 0;
            }

            var slot = Interlocked.Increment(ref _readCount);
            if (slot == 2)
            {
                _bothRead.TrySetResult();
            }

            await _bothRead.Task.WaitAsync(TimeSpan.FromSeconds(5), cancellationToken);
            return slot;
        }

        public async Task<bool> WaitForBothCategorizedAndTurnAsync(Guid documentId, CancellationToken cancellationToken)
        {
            if (_targetDocumentId != documentId)
            {
                return false;
            }

            // Wait until both pushes have completed CategorizeDocumentsAsync and emitted PushCategorized.
            var arrived = Interlocked.Increment(ref _categorizedCount);
            if (arrived == 2)
            {
                _bothCategorized.TrySetResult();
            }

            await _bothCategorized.Task.WaitAsync(TimeSpan.FromSeconds(5), cancellationToken);

            if (Interlocked.CompareExchange(ref _firstWriterClaimed, 1, 0) == 0)
            {
                return true;
            }

            await _firstWriterFinished.Task.WaitAsync(TimeSpan.FromSeconds(5), cancellationToken);
            return false;
        }

        public void NotifyFirstWriterCompleted()
        {
            _firstWriterFinished.TrySetResult();
        }
    }

    private sealed class SynchronizedTraceWorkspaceService(
        WorkspaceService inner,
        TraceTwoPartyRaceCoordinator coordinator) : IDocumentService<ReplicatedWorkspace>
    {
        private int _participantSlot;
        private bool _isFirstWriter;

        public IQueryable<ReplicatedWorkspace> GetQueryableDocuments() => inner.GetQueryableDocuments();

        public Task<List<ReplicatedWorkspace>> ExecuteQueryAsync(
            IQueryable<ReplicatedWorkspace> query,
            CancellationToken cancellationToken) =>
            inner.ExecuteQueryAsync(query, cancellationToken);

        public async Task<ReplicatedWorkspace?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken)
        {
            var doc = await inner.GetDocumentByIdAsync(id, cancellationToken);
            if (_participantSlot == 0 && coordinator.IsTarget(id))
            {
                _participantSlot = await coordinator.ArriveAfterGetDocumentByIdAsync(id, cancellationToken);
            }

            return doc;
        }

        public Task<ReplicatedWorkspace> CreateDocumentAsync(
            ReplicatedWorkspace document,
            CancellationToken cancellationToken) =>
            inner.CreateDocumentAsync(document, cancellationToken);

        public async Task<ReplicatedWorkspace> UpdateDocumentAsync(
            ReplicatedWorkspace document,
            CancellationToken cancellationToken)
        {
            if (await coordinator.WaitForBothCategorizedAndTurnAsync(document.Id, cancellationToken))
            {
                _isFirstWriter = true;
            }

            return await inner.UpdateDocumentAsync(document, cancellationToken);
        }

        public Task<ReplicatedWorkspace> MarkAsDeletedAsync(
            ReplicatedWorkspace document,
            CancellationToken cancellationToken) =>
            inner.MarkAsDeletedAsync(document, cancellationToken);

        public bool AreDocumentsEqual(ReplicatedWorkspace document1, ReplicatedWorkspace document2) =>
            inner.AreDocumentsEqual(document1, document2);

        public Task SaveChangesAsync(CancellationToken cancellationToken) =>
            inner.SaveChangesAsync(cancellationToken);

        public async Task<List<ReplicatedWorkspace>> ExecutePushAsync(
            Func<CancellationToken, Task<List<ReplicatedWorkspace>>> pushAction,
            CancellationToken cancellationToken)
        {
            try
            {
                return await inner.ExecutePushAsync(pushAction, cancellationToken);
            }
            finally
            {
                if (_isFirstWriter)
                {
                    coordinator.NotifyFirstWriterCompleted();
                }
            }
        }
    }

    private sealed class WorkspaceServiceSpyState
    {
        private int _readCallCount;
        private int _mutatingCallCount;

        public int ReadCallCount => Volatile.Read(ref _readCallCount);
        public int MutatingCallCount => Volatile.Read(ref _mutatingCallCount);
        public Action<Guid?, Guid>? OnDocumentRead { get; set; }
        public Action<Guid?, Guid>? OnStagedWrite { get; set; }

        public void IncrementReadCallCount() => Interlocked.Increment(ref _readCallCount);
        public void IncrementMutatingCallCount() => Interlocked.Increment(ref _mutatingCallCount);
    }

    private sealed class SpyWorkspaceService(
        WorkspaceService inner,
        WorkspaceServiceSpyState state) : IDocumentService<ReplicatedWorkspace>
    {
        public IQueryable<ReplicatedWorkspace> GetQueryableDocuments() => inner.GetQueryableDocuments();

        public Task<List<ReplicatedWorkspace>> ExecuteQueryAsync(
            IQueryable<ReplicatedWorkspace> query,
            CancellationToken cancellationToken) =>
            inner.ExecuteQueryAsync(query, cancellationToken);

        public async Task<ReplicatedWorkspace?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken)
        {
            state.IncrementReadCallCount();
            var doc = await inner.GetDocumentByIdAsync(id, cancellationToken);
            if (doc is not null)
            {
                state.OnDocumentRead?.Invoke(ReplicationDiagnostics.CurrentPushId, id);
            }

            return doc;
        }

        public Task<ReplicatedWorkspace> CreateDocumentAsync(
            ReplicatedWorkspace document,
            CancellationToken cancellationToken)
        {
            state.IncrementMutatingCallCount();
            state.OnStagedWrite?.Invoke(ReplicationDiagnostics.CurrentPushId, document.Id);
            return inner.CreateDocumentAsync(document, cancellationToken);
        }

        public Task<ReplicatedWorkspace> UpdateDocumentAsync(
            ReplicatedWorkspace document,
            CancellationToken cancellationToken)
        {
            state.IncrementMutatingCallCount();
            state.OnStagedWrite?.Invoke(ReplicationDiagnostics.CurrentPushId, document.Id);
            return inner.UpdateDocumentAsync(document, cancellationToken);
        }

        public Task<ReplicatedWorkspace> MarkAsDeletedAsync(
            ReplicatedWorkspace document,
            CancellationToken cancellationToken)
        {
            state.IncrementMutatingCallCount();
            state.OnStagedWrite?.Invoke(ReplicationDiagnostics.CurrentPushId, document.Id);
            return inner.MarkAsDeletedAsync(document, cancellationToken);
        }

        public bool AreDocumentsEqual(ReplicatedWorkspace document1, ReplicatedWorkspace document2) =>
            inner.AreDocumentsEqual(document1, document2);

        public Task SaveChangesAsync(CancellationToken cancellationToken) =>
            inner.SaveChangesAsync(cancellationToken);

        public Task<List<ReplicatedWorkspace>> ExecutePushAsync(
            Func<CancellationToken, Task<List<ReplicatedWorkspace>>> pushAction,
            CancellationToken cancellationToken) =>
            inner.ExecutePushAsync(pushAction, cancellationToken);
    }

    private sealed class NullableTopicsWorkspaceService(
        LiveDocsDbContext dbContext,
        IEventPublisher eventPublisher) : WorkspaceService(dbContext, eventPublisher)
    {
        protected override ReplicatedWorkspace MapToDocument(Workspace entityToMap)
        {
            var mapped = base.MapToDocument(entityToMap);
            return entityToMap.Topics.Count == 0
                ? mapped with { Topics = null }
                : mapped;
        }
    }

    private sealed class MutatingEventPublisher(
        object sync,
        HashSet<Guid> trackedIds,
        List<string> eventOrder) : IEventPublisher
    {
        public Task PublishDocumentChangedEventAsync<TDocument>(
            TDocument changedDocument,
            CancellationToken cancellationToken = default)
            where TDocument : IReplicatedDocument
        {
            if (trackedIds.Contains(changedDocument.Id))
            {
                lock (sync)
                {
                    eventOrder.Add("EventPublisher");
                }

                changedDocument.Topics?.Add("mutated-by-publisher");
            }

            return Task.CompletedTask;
        }
    }

    private sealed class CallbackObserver<T>(Action<T> onNext) : IObserver<T>
    {
        public void OnCompleted()
        {
        }

        public void OnError(Exception error)
        {
        }

        public void OnNext(T value)
        {
            onNext(value);
        }
    }
}
