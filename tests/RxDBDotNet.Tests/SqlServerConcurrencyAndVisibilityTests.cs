using System;
using System.Collections.Generic;
using System.ComponentModel.DataAnnotations;
using System.Data;
using System.Data.Common;
using System.Diagnostics.CodeAnalysis;
using System.Globalization;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Json;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using FluentAssertions;
using LiveDocs.GraphQLApi.Data;
using LiveDocs.GraphQLApi.Infrastructure;
using LiveDocs.GraphQLApi.Models.Entities;
using LiveDocs.GraphQLApi.Models.Replication;
using LiveDocs.GraphQLApi.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Diagnostics;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Moq;
using RT.Comb;
using RxDBDotNet.Documents;
using RxDBDotNet.Services;
using RxDBDotNet.SqlServer;
using RxDBDotNet.Tests.Setup;
using RxDBDotNet.Tests.Utils;

namespace RxDBDotNet.Tests;

[Collection("DockerSetup")]
public sealed class SqlServerConcurrencyAndVisibilityTests : IAsyncLifetime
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
    public async Task DeterministicToctouBarrierRace_ShouldPreventLostUpdateAndReturnCleanRxDBConflict()
    {
        // Arrange: synchronize two concurrent pushes right after GetDocumentByIdAsync observes v1.
        var coordinator = new TwoPartyRaceCoordinator();
        _testContext = new TestScenarioBuilder()
            .ConfigureServices(services =>
            {
                services.AddSingleton(coordinator);
                services.AddScoped<WorkspaceService>();
                services.RemoveAll<IDocumentService<ReplicatedWorkspace>>();
                services.AddScoped<IDocumentService<ReplicatedWorkspace>>(sp =>
                    new SynchronizedWorkspaceService(
                        sp.GetRequiredService<WorkspaceService>(),
                        sp.GetRequiredService<TwoPartyRaceCoordinator>()));
            })
            .Build();

        var (initialWorkspace, _) = await _testContext.HttpClient.CreateWorkspaceAsync(_testContext.CancellationToken);
        var workspaceId = initialWorkspace.Id!.Value;
        var topics = initialWorkspace.Topics?.Value ?? [workspaceId.ToString("D")];
        var initialMaster = new
        {
            id = workspaceId,
            name = initialWorkspace.Name!.Value,
            updatedAt = initialWorkspace.UpdatedAt!.Value.ToUniversalTime().ToString("O"),
            isDeleted = initialWorkspace.IsDeleted!.Value,
            topics,
        };

        var winnerName = $"win-{Guid.NewGuid():N}"[..24];
        var loserName = $"lose-{Guid.NewGuid():N}"[..24];
        coordinator.ArmForDocument(workspaceId);

        // Act: launch both HTTP pushes simultaneously; both read v1 at the barrier before either writes.
        var pushATask = PostPushWorkspaceAsync(
        [
            new
            {
                assumedMasterState = initialMaster,
                newDocumentState = new
                {
                    id = workspaceId,
                    name = winnerName,
                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                    isDeleted = false,
                    topics,
                },
            },
        ]);

        var pushBTask = PostPushWorkspaceAsync(
        [
            new
            {
                assumedMasterState = initialMaster,
                newDocumentState = new
                {
                    id = workspaceId,
                    name = loserName,
                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                    isDeleted = false,
                    topics,
                },
            },
        ]);

        var results = await Task.WhenAll(pushATask, pushBTask);
        coordinator.Disarm();

        // Assert: exactly one writer commits cleanly and the other receives the winning document as a clean RxDB conflict.
        coordinator.BarrierParticipantCount.Should().Be(2, "both concurrent pushes must observe v1 before either saves");

        var succeeded = results.Where(r => r.Conflicts.Count == 0).ToList();
        var conflicted = results.Where(r => r.Conflicts.Count > 0).ToList();

        succeeded.Should().ContainSingle("exactly one racing writer must commit cleanly");
        conflicted.Should().ContainSingle("the losing writer must receive a deterministic RxDB conflict");

        foreach (var result in results)
        {
            result.TopLevelErrorCount.Should().Be(0, $"unexpected GraphQL error: {result.RawBody}");
            result.PayloadErrorCount.Should().Be(0, $"unexpected mutation error: {result.RawBody}");
        }

        var conflictDoc = conflicted[0].Conflicts.Should().ContainSingle().Subject;
        conflictDoc.Id.Should().Be(workspaceId);
        conflictDoc.Name.Should().BeOneOf(winnerName, loserName);

        await using var scope = _testContext.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        var persisted = await dbContext.Workspaces
            .AsNoTracking()
            .SingleAsync(w => w.ReplicatedDocumentId == workspaceId, _testContext.CancellationToken);

        persisted.Name.Should().Be(conflictDoc.Name, "losing writer must never silently overwrite committed state");

        // Verify the losing client can immediately resolve and retry using the returned conflict document.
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
        ]);

        retryResult.TopLevelErrorCount.Should().Be(0, retryResult.RawBody);
        retryResult.PayloadErrorCount.Should().Be(0, retryResult.RawBody);
        retryResult.Conflicts.Should().BeEmpty();

        var converged = await dbContext.Workspaces
            .AsNoTracking()
            .SingleAsync(w => w.ReplicatedDocumentId == workspaceId, _testContext.CancellationToken);
        converged.Name.Should().Be(mergedName);
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task ConcurrentDuplicateCreateRace_ShouldCommitOnceAndReturnWinningDocumentAsCleanConflict(bool useIdenticalName)
    {
        // Arrange: two concurrent creates with the same Id and assumedMasterState = null synchronize after GetDocumentByIdAsync returns null.
        var coordinator = new TwoPartyRaceCoordinator();
        _testContext = new TestScenarioBuilder()
            .ConfigureServices(services =>
            {
                services.AddSingleton(coordinator);
                services.AddScoped<WorkspaceService>();
                services.RemoveAll<IDocumentService<ReplicatedWorkspace>>();
                services.AddScoped<IDocumentService<ReplicatedWorkspace>>(sp =>
                    new SynchronizedWorkspaceService(
                        sp.GetRequiredService<WorkspaceService>(),
                        sp.GetRequiredService<TwoPartyRaceCoordinator>()));
            })
            .Build();

        var sharedWorkspaceId = Provider.Sql.Create();
        var nameA = $"dupA-{Guid.NewGuid():N}"[..24];
        var nameB = useIdenticalName ? nameA : $"dupB-{Guid.NewGuid():N}"[..24];
        var topics = new[] { sharedWorkspaceId.ToString("D") };

        coordinator.ArmForDocument(sharedWorkspaceId);

        // Act: launch both creates simultaneously.
        var createATask = PostPushWorkspaceAsync(
        [
            new
            {
                assumedMasterState = (object?)null,
                newDocumentState = new
                {
                    id = sharedWorkspaceId,
                    name = nameA,
                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                    isDeleted = false,
                    topics,
                },
            },
        ]);

        var createBTask = PostPushWorkspaceAsync(
        [
            new
            {
                assumedMasterState = (object?)null,
                newDocumentState = new
                {
                    id = sharedWorkspaceId,
                    name = nameB,
                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                    isDeleted = false,
                    topics,
                },
            },
        ]);

        var results = await Task.WhenAll(createATask, createBTask);
        coordinator.Disarm();

        // Assert: zero 500s / GraphQL errors; one create commits, the other returns the winning created document as a clean conflict.
        coordinator.BarrierParticipantCount.Should().Be(2, "both creates must observe null before either inserts");

        foreach (var result in results)
        {
            result.TopLevelErrorCount.Should().Be(0, $"unexpected GraphQL error: {result.RawBody}");
            result.PayloadErrorCount.Should().Be(0, $"unexpected mutation error: {result.RawBody}");
        }

        var succeeded = results.Where(r => r.Conflicts.Count == 0).ToList();
        var conflicted = results.Where(r => r.Conflicts.Count > 0).ToList();

        succeeded.Should().ContainSingle("exactly one concurrent create must succeed");
        conflicted.Should().ContainSingle("the duplicate create must receive the winning document as a clean RxDB conflict");

        var conflictDoc = conflicted[0].Conflicts.Should().ContainSingle().Subject;
        conflictDoc.Id.Should().Be(sharedWorkspaceId);
        conflictDoc.Name.Should().BeOneOf(nameA, nameB);

        await using var scope = _testContext.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        var persistedRows = await dbContext.Workspaces
            .AsNoTracking()
            .Where(w => w.ReplicatedDocumentId == sharedWorkspaceId)
            .ToListAsync(_testContext.CancellationToken);

        persistedRows.Should().ContainSingle();
        persistedRows[0].Name.Should().Be(conflictDoc.Name);
    }

    [Fact]
    public async Task RcsiMinActiveRowVersionPullVisibility_ShouldNotSkipUncommittedTransactionAndDeliverBothAfterCommit()
    {
        // Arrange: verify RCSI is enabled on the SQL Server test database and pull queries emit MIN_ACTIVE_ROWVERSION().
        _testContext = new TestScenarioBuilder().Build();

        await using (var checkScope = _testContext.Factory.Services.CreateAsyncScope())
        {
            var dbContext = checkScope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
            var rcsiEnabled = await dbContext.Database.IsReadCommittedSnapshotEnabledAsync(_testContext.CancellationToken);
            rcsiEnabled.Should().BeTrue("SQL Server test database must run with READ_COMMITTED_SNAPSHOT ON");

            var workspaceService = checkScope.ServiceProvider.GetRequiredService<IDocumentService<ReplicatedWorkspace>>();
            var pullSql = workspaceService.GetQueryableDocuments().ToQueryString();
            pullSql.Should().Contain("MIN_ACTIVE_ROWVERSION()", "pull queries must enforce RowVersion < MIN_ACTIVE_ROWVERSION()");
        }

        var (doc1, _) = await _testContext.HttpClient.CreateWorkspaceAsync(_testContext.CancellationToken);
        var (doc2, _) = await _testContext.HttpClient.CreateWorkspaceAsync(_testContext.CancellationToken);
        var doc1Id = doc1.Id!.Value;
        var doc2Id = doc2.Id!.Value;
        var targetIds = new[] { doc1Id, doc2Id };

        // Establish a baseline checkpoint covering both initial documents.
        var baselinePull = await PullWorkspacesByIdsAsync(targetIds, checkpoint: null, limit: 10);
        baselinePull.Documents.Should().HaveCount(2);
        var baselineCheckpoint = baselinePull.Checkpoint;

        var doc1UpdatedName = $"tx1-{Guid.NewGuid():N}"[..24];
        var doc2UpdatedName = $"tx2-{Guid.NewGuid():N}"[..24];

        // Act 1: open Tx1 and update doc1 (acquiring an active uncommitted rowversion R1 and DB timestamp T1), leaving Tx1 uncommitted.
        var connectionString = Environment.GetEnvironmentVariable(ConfigKeys.DbConnectionString)
                               ?? throw new InvalidOperationException($"The '{ConfigKeys.DbConnectionString}' env variable must be set.");

        await using var tx1Connection = new SqlConnection(connectionString);
        await tx1Connection.OpenAsync(_testContext.CancellationToken);
        await using var tx1 = (SqlTransaction)await tx1Connection.BeginTransactionAsync(
            IsolationLevel.ReadCommitted,
            _testContext.CancellationToken);

        await using (var updateCmd = tx1Connection.CreateCommand())
        {
            updateCmd.Transaction = tx1;
            updateCmd.CommandText = """
                UPDATE [dbo].[Workspaces]
                SET [Name] = @name, [UpdatedAt] = SYSDATETIMEOFFSET()
                WHERE [ReplicatedDocumentId] = @docId;
                """;
            updateCmd.Parameters.Add(new SqlParameter("@name", SqlDbType.NVarChar, 30) { Value = doc1UpdatedName });
            updateCmd.Parameters.Add(new SqlParameter("@docId", SqlDbType.UniqueIdentifier) { Value = doc1Id });
            var rowsAffected = await updateCmd.ExecuteNonQueryAsync(_testContext.CancellationToken);
            rowsAffected.Should().Be(1);
        }

        // Wait briefly so Tx2's DB timestamp T2 is strictly after Tx1's T1.
        await Task.Delay(50, _testContext.CancellationToken);

        // Act 2: commit Tx2 updating doc2 via normal GraphQL push while Tx1 remains uncommitted.
        var doc2Push = await PostPushWorkspaceAsync(
        [
            new
            {
                assumedMasterState = new
                {
                    id = doc2Id,
                    name = doc2.Name!.Value,
                    updatedAt = doc2.UpdatedAt!.Value.ToUniversalTime().ToString("O"),
                    isDeleted = doc2.IsDeleted!.Value,
                    topics = doc2.Topics?.Value ?? [doc2Id.ToString("D")],
                },
                newDocumentState = new
                {
                    id = doc2Id,
                    name = doc2UpdatedName,
                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                    isDeleted = false,
                    topics = doc2.Topics?.Value ?? [doc2Id.ToString("D")],
                },
            },
        ]);
        doc2Push.TopLevelErrorCount.Should().Be(0, doc2Push.RawBody);
        doc2Push.PayloadErrorCount.Should().Be(0, doc2Push.RawBody);
        doc2Push.Conflicts.Should().BeEmpty();

        // Act 3: execute pull while Tx1 is still open -> MIN_ACTIVE_ROWVERSION() must hold back doc2 so checkpoint does NOT leap past Tx1.
        var pullWhileTx1Open = await PullWorkspacesByIdsAsync(targetIds, baselineCheckpoint, limit: 10);
        pullWhileTx1Open.Documents.Should().BeEmpty(
            "RCSI pull with RowVersion < MIN_ACTIVE_ROWVERSION() must not return doc2 or advance checkpoint past uncommitted Tx1");
        pullWhileTx1Open.Checkpoint.LastDocumentId.Should().Be(baselineCheckpoint.LastDocumentId);
        pullWhileTx1Open.Checkpoint.UpdatedAtRaw.Should().Be(baselineCheckpoint.UpdatedAtRaw);

        // Act 4: commit Tx1 and pull again from the unchanged checkpoint.
        await tx1.CommitAsync(_testContext.CancellationToken);

        var pullAfterTx1Commit = await PullWorkspacesByIdsAsync(targetIds, baselineCheckpoint, limit: 10);

        // Assert: BOTH doc1 and doc2 arrive in commit/timestamp order with zero skipped documents.
        pullAfterTx1Commit.Documents.Should().HaveCount(2, "both doc1 and doc2 must become visible once Tx1 commits");
        pullAfterTx1Commit.Documents[0].Id.Should().Be(doc1Id, "doc1 (T1) must arrive before doc2 (T2)");
        pullAfterTx1Commit.Documents[0].Name.Should().Be(doc1UpdatedName);
        pullAfterTx1Commit.Documents[1].Id.Should().Be(doc2Id);
        pullAfterTx1Commit.Documents[1].Name.Should().Be(doc2UpdatedName);

        var caughtUpPull = await PullWorkspacesByIdsAsync(targetIds, pullAfterTx1Commit.Checkpoint, limit: 10);
        caughtUpPull.Documents.Should().BeEmpty("pulling from the post-commit checkpoint must terminate cleanly");
    }

    [Fact]
    public void StartupValidation_WhenRowVersionOrReplicationFunctionsMissing_ShouldFailClosedImmediately()
    {
        var eventPublisher = new Mock<IEventPublisher>().Object;

        // 1. Missing [Timestamp] / .IsRowVersion() configuration fails closed on both model validation and service construction.
        using (var missingRowVersionContext = new MissingRowVersionDbContext())
        {
            Action validateModel = () => missingRowVersionContext.ValidateSqlServerReplicationModel();
            validateModel.Should()
                .Throw<InvalidOperationException>()
                .WithMessage("*RowVersion*rowversion*");

            Action constructService = () => _ = new MissingRowVersionDocumentService(missingRowVersionContext, eventPublisher);
            constructService.Should()
                .Throw<InvalidOperationException>()
                .WithMessage("*RowVersion*rowversion*");
        }

        // 2. Non-rowversion column type (varbinary(8)) fails closed even if IsConcurrencyToken and ValueGeneratedOnAddOrUpdate are set.
        using (var wrongColumnTypeContext = new WrongColumnTypeRowVersionDbContext())
        {
            Action validateModel = () => wrongColumnTypeContext.ValidateSqlServerReplicationModel();
            validateModel.Should()
                .Throw<InvalidOperationException>()
                .WithMessage("*varbinary(8)*rowversion*");
        }

        // 3. Missing SQL Server replication DbFunction registration fails closed immediately.
        using (var missingFunctionsContext = new MissingFunctionsDbContext())
        {
            Action validateModel = () => missingFunctionsContext.ValidateSqlServerReplicationModel();
            validateModel.Should()
                .Throw<InvalidOperationException>()
                .WithMessage("*ConfigureSqlServerReplication*");

            Action constructService = () => _ = new MissingFunctionsDocumentService(missingFunctionsContext, eventPublisher);
            constructService.Should()
                .Throw<InvalidOperationException>()
                .WithMessage("*ConfigureSqlServerReplication*");
        }

        // 4. Properly configured LiveDocsDbContext passes validation cleanly.
        using var validContext = new LiveDocsDbContext();
        Action validateValidModel = () => validContext.ValidateSqlServerReplicationModel();
        validateValidModel.Should().NotThrow();
    }

    [Fact]
    public async Task DocumentConcurrencyException_WhenReCategorizeFindsZeroConflicts_ShouldFallbackToConflictingDocumentIds()
    {
        // Arrange: simulate an ABA concurrency race where ExecutePushAsync rolls back with DocumentConcurrencyException([id])
        // even though the server document currently equals AssumedMasterState.
        var throwOnceFlag = new ThrowOnceState();
        _testContext = new TestScenarioBuilder()
            .ConfigureServices(services =>
            {
                services.AddSingleton(throwOnceFlag);
                services.AddScoped<WorkspaceService>();
                services.RemoveAll<IDocumentService<ReplicatedWorkspace>>();
                services.AddScoped<IDocumentService<ReplicatedWorkspace>>(sp =>
                    new AbaConcurrencyWorkspaceService(
                        sp.GetRequiredService<WorkspaceService>(),
                        sp.GetRequiredService<ThrowOnceState>()));
            })
            .Build();

        var (workspace, _) = await _testContext.HttpClient.CreateWorkspaceAsync(_testContext.CancellationToken);
        var workspaceId = workspace.Id!.Value;
        var topics = workspace.Topics?.Value ?? [workspaceId.ToString("D")];
        throwOnceFlag.Arm(workspaceId);

        // Act: push a valid update whose ExecutePushAsync throws DocumentConcurrencyException([workspaceId]).
        var result = await PostPushWorkspaceAsync(
        [
            new
            {
                assumedMasterState = new
                {
                    id = workspaceId,
                    name = workspace.Name!.Value,
                    updatedAt = workspace.UpdatedAt!.Value.ToUniversalTime().ToString("O"),
                    isDeleted = workspace.IsDeleted!.Value,
                    topics,
                },
                newDocumentState = new
                {
                    id = workspaceId,
                    name = $"aba-{Guid.NewGuid():N}"[..24],
                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                    isDeleted = false,
                    topics,
                },
            },
        ]);

        // Assert: MutationResolver must never return an empty conflict array after a rolled-back DocumentConcurrencyException.
        result.TopLevelErrorCount.Should().Be(0, result.RawBody);
        result.PayloadErrorCount.Should().Be(0, result.RawBody);
        var conflict = result.Conflicts.Should().ContainSingle().Subject;
        conflict.Id.Should().Be(workspaceId);
        conflict.Name.Should().Be(workspace.Name!.Value);
    }

    [Fact]
    public async Task PushCreate_WithDistinctDocumentIdCollidingOnNonIdUniqueIndex_ShouldNotMasqueradeAsSameDocumentConflict()
    {
        // Arrange: create Workspace 1 with a unique Name, then try to create a DIFFERENT document ID with the same Name.
        _testContext = new TestScenarioBuilder().Build();
        var (existingWorkspace, _) = await _testContext.HttpClient.CreateWorkspaceAsync(_testContext.CancellationToken);
        var differentId = Provider.Sql.Create();

        // Act
        var result = await PostPushWorkspaceAsync(
        [
            new
            {
                assumedMasterState = (object?)null,
                newDocumentState = new
                {
                    id = differentId,
                    name = existingWorkspace.Name!.Value,
                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                    isDeleted = false,
                    topics = new[] { differentId.ToString("D") },
                },
            },
        ],
        allowNonSuccessStatus: true);

        // Assert: a business unique-index violation on a distinct document ID must surface as an error, not a bogus conflict or silent success.
        result.TopLevelErrorCount.Should().BeGreaterThan(0, $"expected GraphQL error for duplicate Workspace.Name, got: {result.RawBody}");
        result.RawBody.Should().Contain("An error occurred while saving the entity changes");
        result.Conflicts.Should().BeEmpty();

        await using var scope = _testContext.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        (await dbContext.Workspaces.AsNoTracking().AnyAsync(w => w.ReplicatedDocumentId == differentId, _testContext.CancellationToken))
            .Should().BeFalse("failed non-ID unique index insert must be rolled back");
    }

    [Fact]
    public async Task DocumentConcurrencyException_WhenExplicitConflictingIdIsUnreadable_ShouldFailClosedInsteadOfReturningUnrelatedBatchRow()
    {
        var throwOnceFlag = new ThrowOnceState();
        _testContext = new TestScenarioBuilder()
            .ConfigureServices(services =>
            {
                services.AddSingleton(throwOnceFlag);
                services.AddScoped<WorkspaceService>();
                services.RemoveAll<IDocumentService<ReplicatedWorkspace>>();
                services.AddScoped<IDocumentService<ReplicatedWorkspace>>(sp =>
                    new AbaConcurrencyWorkspaceService(
                        sp.GetRequiredService<WorkspaceService>(),
                        sp.GetRequiredService<ThrowOnceState>()));
            })
            .Build();

        var (existingY, _) = await _testContext.HttpClient.CreateWorkspaceAsync(_testContext.CancellationToken);
        var workspaceYId = existingY.Id!.Value;
        var topicsY = existingY.Topics?.Value ?? [workspaceYId.ToString("D")];
        var missingXId = Provider.Sql.Create();

        throwOnceFlag.Arm(missingXId);

        var result = await PostPushWorkspaceAsync(
        [
            new
            {
                assumedMasterState = (object?)null,
                newDocumentState = new
                {
                    id = missingXId,
                    name = $"miss-{Guid.NewGuid():N}"[..24],
                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                    isDeleted = false,
                    topics = new[] { missingXId.ToString("D") },
                },
            },
            new
            {
                assumedMasterState = new
                {
                    id = workspaceYId,
                    name = existingY.Name!.Value,
                    updatedAt = existingY.UpdatedAt!.Value.ToUniversalTime().ToString("O"),
                    isDeleted = existingY.IsDeleted!.Value,
                    topics = topicsY,
                },
                newDocumentState = new
                {
                    id = workspaceYId,
                    name = $"updY-{Guid.NewGuid():N}"[..24],
                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                    isDeleted = false,
                    topics = topicsY,
                },
            },
        ],
        allowNonSuccessStatus: true);

        result.TopLevelErrorCount.Should().BeGreaterThan(0, result.RawBody);
        result.Conflicts.Should().BeEmpty();
    }

    [Fact]
    public async Task DocumentConcurrencyException_WhenConflictingIdsEmpty_ShouldFallbackToBatchDocuments()
    {
        var throwOnceFlag = new ThrowOnceState();
        _testContext = new TestScenarioBuilder()
            .ConfigureServices(services =>
            {
                services.AddSingleton(throwOnceFlag);
                services.AddScoped<WorkspaceService>();
                services.RemoveAll<IDocumentService<ReplicatedWorkspace>>();
                services.AddScoped<IDocumentService<ReplicatedWorkspace>>(sp =>
                    new EmptyIdsConcurrencyWorkspaceService(
                        sp.GetRequiredService<WorkspaceService>(),
                        sp.GetRequiredService<ThrowOnceState>()));
            })
            .Build();

        var (workspace, _) = await _testContext.HttpClient.CreateWorkspaceAsync(_testContext.CancellationToken);
        var workspaceId = workspace.Id!.Value;
        var topics = workspace.Topics?.Value ?? [workspaceId.ToString("D")];
        throwOnceFlag.Arm(workspaceId);

        var result = await PostPushWorkspaceAsync(
        [
            new
            {
                assumedMasterState = new
                {
                    id = workspaceId,
                    name = workspace.Name!.Value,
                    updatedAt = workspace.UpdatedAt!.Value.ToUniversalTime().ToString("O"),
                    isDeleted = workspace.IsDeleted!.Value,
                    topics,
                },
                newDocumentState = new
                {
                    id = workspaceId,
                    name = $"emp-{Guid.NewGuid():N}"[..24],
                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                    isDeleted = false,
                    topics,
                },
            },
        ]);

        result.TopLevelErrorCount.Should().Be(0, result.RawBody);
        result.PayloadErrorCount.Should().Be(0, result.RawBody);
        var conflict = result.Conflicts.Should().ContainSingle().Subject;
        conflict.Id.Should().Be(workspaceId);
        conflict.Name.Should().Be(workspace.Name!.Value);
    }

    [Fact]
    public async Task AmbientTransaction_ExecutePushAndSaveChanges_ShouldFailClosedWithoutPublishingEvents()
    {
        _testContext = new TestScenarioBuilder().Build();
        var ct = _testContext.CancellationToken;
        var connectionString = Environment.GetEnvironmentVariable(ConfigKeys.DbConnectionString)
                               ?? throw new InvalidOperationException($"The '{ConfigKeys.DbConnectionString}' env variable must be set.");

        var options = new DbContextOptionsBuilder<LiveDocsDbContext>()
            .UseSqlServer(connectionString)
            .Options;

        await using var dbContext = new LiveDocsDbContext(options);
        var publisher = new RecordingEventPublisher();
        var service = new WorkspaceService(dbContext, publisher);

        await using var ambientTransaction = await dbContext.Database.BeginTransactionAsync(ct);

        Func<Task<List<ReplicatedWorkspace>>> executePush = () => service.ExecutePushAsync(_ => Task.FromResult(new List<ReplicatedWorkspace>()), ct);
        await executePush.Should().ThrowAsync<InvalidOperationException>().WithMessage("*ambient database transaction*");

        var docId = Provider.Sql.Create();
        await service.CreateDocumentAsync(
            new ReplicatedWorkspace
            {
                Id = docId,
                Name = $"amb-{Guid.NewGuid():N}"[..24],
                UpdatedAt = DateTimeOffset.UtcNow,
                IsDeleted = false,
                Topics = [docId.ToString("D")],
            },
            ct);

        Func<Task> saveStandalone = () => service.SaveChangesAsync(ct);
        await saveStandalone.Should().ThrowAsync<InvalidOperationException>().WithMessage("*ambient database transaction*");

        await ambientTransaction.RollbackAsync(ct);
        publisher.PublishedDocuments.Should().BeEmpty();
    }

    [Fact]
    public async Task StandaloneSaveChanges_WithRetryingExecutionStrategy_ShouldPreserveWritesAndOccAcrossTransientFailure()
    {
        _testContext = new TestScenarioBuilder().Build();
        var ct = _testContext.CancellationToken;
        var connectionString = Environment.GetEnvironmentVariable(ConfigKeys.DbConnectionString)
                               ?? throw new InvalidOperationException($"The '{ConfigKeys.DbConnectionString}' env variable must be set.");

        var commandInterceptor = new TransientFailureCommandInterceptor();
        var transactionInterceptor = new TransientFailureTransactionInterceptor();
        var options = new DbContextOptionsBuilder<LiveDocsDbContext>()
            .UseSqlServer(
                connectionString,
                sql => sql.EnableRetryOnFailure(maxRetryCount: 3, maxRetryDelay: TimeSpan.FromMilliseconds(50), errorNumbersToAdd: null))
            .AddInterceptors(commandInterceptor, transactionInterceptor)
            .Options;

        var publisher = new RecordingEventPublisher();
        var docId = Provider.Sql.Create();
        var createdName = $"rtryC-{Guid.NewGuid():N}"[..24];
        var updatedName = $"rtryU-{Guid.NewGuid():N}"[..24];

        await using (var createContext = new LiveDocsDbContext(options))
        {
            var service = new WorkspaceService(createContext, publisher);
            await service.CreateDocumentAsync(
                new ReplicatedWorkspace
                {
                    Id = docId,
                    Name = createdName,
                    UpdatedAt = DateTimeOffset.UtcNow,
                    IsDeleted = false,
                    Topics = [docId.ToString("D")],
                },
                ct);

            commandInterceptor.ArmTransientOnNextSysDateTimeOffset();
            await service.SaveChangesAsync(ct);

            commandInterceptor.InjectedFailures.Should().Be(1);
            createContext.ChangeTracker.Entries().Should().OnlyContain(e => e.State == EntityState.Unchanged);
            publisher.PublishedDocuments.Should().ContainSingle(d => d.Id == docId);
        }

        await using (var updateContext = new LiveDocsDbContext(options))
        {
            publisher.PublishedDocuments.Clear();
            var service = new WorkspaceService(updateContext, publisher);
            var fetched = await service.GetDocumentByIdAsync(docId, ct);
            fetched.Should().NotBeNull();
            fetched!.Name.Should().Be(createdName);

            await service.UpdateDocumentAsync(
                new ReplicatedWorkspace
                {
                    Id = docId,
                    Name = updatedName,
                    UpdatedAt = DateTimeOffset.UtcNow,
                    IsDeleted = false,
                    Topics = [docId.ToString("D")],
                },
                ct);

            commandInterceptor.ArmTransientOnNextSysDateTimeOffset();
            await service.SaveChangesAsync(ct);

            commandInterceptor.InjectedFailures.Should().Be(2);
            updateContext.ChangeTracker.Entries().Should().OnlyContain(e => e.State == EntityState.Unchanged);
            publisher.PublishedDocuments.Should().ContainSingle(d => d.Id == docId);
        }

        await using (var deleteContext = new LiveDocsDbContext(options))
        {
            publisher.PublishedDocuments.Clear();
            var service = new WorkspaceService(deleteContext, publisher);
            var fetched = await service.GetDocumentByIdAsync(docId, ct);
            fetched.Should().NotBeNull();
            fetched!.Name.Should().Be(updatedName);

            await service.MarkAsDeletedAsync(
                new ReplicatedWorkspace
                {
                    Id = docId,
                    Name = updatedName,
                    UpdatedAt = DateTimeOffset.UtcNow,
                    IsDeleted = true,
                    Topics = [docId.ToString("D")],
                },
                ct);

            transactionInterceptor.ArmTransientOnNextCommit();
            await service.SaveChangesAsync(ct);

            transactionInterceptor.InjectedFailures.Should().Be(1);
            deleteContext.ChangeTracker.Entries().Should().OnlyContain(e => e.State == EntityState.Unchanged);
            publisher.PublishedDocuments.Should().ContainSingle(d => d.Id == docId);
        }

        await using (var verifyContext = new LiveDocsDbContext(options))
        {
            var persisted = await verifyContext.Workspaces
                .AsNoTracking()
                .SingleAsync(w => w.ReplicatedDocumentId == docId, ct);
            persisted.Name.Should().Be(updatedName);
            persisted.IsDeleted.Should().BeTrue();
        }

        await using (var terminalFailureContext = new LiveDocsDbContext(options))
        {
            publisher.PublishedDocuments.Clear();
            var service = new WorkspaceService(terminalFailureContext, publisher);
            var terminalDocId = Provider.Sql.Create();
            await service.CreateDocumentAsync(
                new ReplicatedWorkspace
                {
                    Id = terminalDocId,
                    Name = $"term-{Guid.NewGuid():N}"[..24],
                    UpdatedAt = DateTimeOffset.UtcNow,
                    IsDeleted = false,
                    Topics = [terminalDocId.ToString("D")],
                },
                ct);

            commandInterceptor.ArmTerminalOnNextSysDateTimeOffset();
            Func<Task> save = () => service.SaveChangesAsync(ct);
            await save.Should().ThrowAsync<InvalidOperationException>().WithMessage("*Simulated terminal failure*");

            terminalFailureContext.ChangeTracker.Entries().Should().BeEmpty();
            publisher.PublishedDocuments.Should().BeEmpty();
        }
    }

    [Fact]
    public async Task StandaloneSaveChanges_WhenDuplicateKeyLookupHitsTransientError_ShouldRetryAndStillReportConflictOrError()
    {
        _testContext = new TestScenarioBuilder().Build();
        var ct = _testContext.CancellationToken;
        var (existingWorkspace, _) = await _testContext.HttpClient.CreateWorkspaceAsync(ct);
        var existingId = existingWorkspace.Id!.Value;
        var existingName = existingWorkspace.Name!.Value;

        var connectionString = Environment.GetEnvironmentVariable(ConfigKeys.DbConnectionString)
                               ?? throw new InvalidOperationException($"The '{ConfigKeys.DbConnectionString}' env variable must be set.");

        var commandInterceptor = new TransientFailureCommandInterceptor();
        var options = new DbContextOptionsBuilder<LiveDocsDbContext>()
            .UseSqlServer(
                connectionString,
                sql => sql.EnableRetryOnFailure(maxRetryCount: 3, maxRetryDelay: TimeSpan.FromMilliseconds(50), errorNumbersToAdd: null))
            .AddInterceptors(commandInterceptor)
            .Options;

        var publisher = new RecordingEventPublisher();

        await using (var dupIdContext = new LiveDocsDbContext(options))
        {
            var service = new WorkspaceService(dupIdContext, publisher);
            await service.CreateDocumentAsync(
                new ReplicatedWorkspace
                {
                    Id = existingId,
                    Name = $"dupR1-{Guid.NewGuid():N}"[..24],
                    UpdatedAt = DateTimeOffset.UtcNow,
                    IsDeleted = false,
                    Topics = [existingId.ToString("D")],
                },
                ct);

            commandInterceptor.ArmTransientOnNextSelectLookup();
            Func<Task> save = () => service.SaveChangesAsync(ct);
            var ex = await save.Should().ThrowAsync<DocumentConcurrencyException>();
            ex.Which.ConflictingDocumentIds.Should().Contain(existingId);

            commandInterceptor.InjectedFailures.Should().Be(1);
            dupIdContext.ChangeTracker.Entries().Should().BeEmpty();
            publisher.PublishedDocuments.Should().BeEmpty();
        }

        await using (var dupNameContext = new LiveDocsDbContext(options))
        {
            var service = new WorkspaceService(dupNameContext, publisher);
            var distinctId = Provider.Sql.Create();
            await service.CreateDocumentAsync(
                new ReplicatedWorkspace
                {
                    Id = distinctId,
                    Name = existingName,
                    UpdatedAt = DateTimeOffset.UtcNow,
                    IsDeleted = false,
                    Topics = [distinctId.ToString("D")],
                },
                ct);

            commandInterceptor.ArmTransientOnNextSelectLookup();
            Func<Task> save = () => service.SaveChangesAsync(ct);
            await save.Should().ThrowAsync<DbUpdateException>();

            commandInterceptor.InjectedFailures.Should().Be(2);
            dupNameContext.ChangeTracker.Entries().Should().BeEmpty();
            publisher.PublishedDocuments.Should().BeEmpty();
        }

        await using (var pushTerminalContext = new LiveDocsDbContext(options))
        {
            var service = new WorkspaceService(pushTerminalContext, publisher);
            commandInterceptor.ArmTerminalOnNextSelectLookup();

            Func<Task<List<ReplicatedWorkspace>>> push = () => service.ExecutePushAsync(
                async innerCt =>
                {
                    await service.CreateDocumentAsync(
                        new ReplicatedWorkspace
                        {
                            Id = existingId,
                            Name = $"dupR2-{Guid.NewGuid():N}"[..24],
                            UpdatedAt = DateTimeOffset.UtcNow,
                            IsDeleted = false,
                            Topics = [existingId.ToString("D")],
                        },
                        innerCt);
                    await service.SaveChangesAsync(innerCt);
                    return [];
                },
                ct);

            await push.Should().ThrowAsync<InvalidOperationException>()
                .WithMessage("*Simulated terminal failure during duplicate-key lookup*");

            pushTerminalContext.ChangeTracker.Entries().Should().BeEmpty();
            publisher.PublishedDocuments.Should().BeEmpty();
        }
    }

    [Fact]
    public async Task NoOpUpdate_WhenUpdateDoesNotModifyFieldsOrUpdatedAt_ShouldStillEnforceRowVersionOccAndNotPublishStaleEvents()
    {
        _testContext = new TestScenarioBuilder().Build();
        var ct = _testContext.CancellationToken;
        var (initialWorkspace, _) = await _testContext.HttpClient.CreateWorkspaceAsync(ct);
        var workspaceId = initialWorkspace.Id!.Value;
        var initialName = initialWorkspace.Name!.Value;
        var winnerName = $"noopW-{Guid.NewGuid():N}"[..24];

        await using var scopeA = _testContext.Factory.Services.CreateAsyncScope();
        await using var scopeB = _testContext.Factory.Services.CreateAsyncScope();
        var dbContextA = scopeA.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        var dbContextB = scopeB.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        var publisherA = new RecordingEventPublisher();
        var publisherB = new RecordingEventPublisher();
        var serviceA = new WorkspaceService(dbContextA, publisherA);
        var serviceB = new NoOpUpdateWorkspaceService(dbContextB, publisherB);

        var observedA = await serviceA.GetDocumentByIdAsync(workspaceId, ct);
        var observedB = await serviceB.GetDocumentByIdAsync(workspaceId, ct);
        observedA.Should().NotBeNull();
        observedB.Should().NotBeNull();

        await serviceB.UpdateDocumentAsync(
            new ReplicatedWorkspace
            {
                Id = workspaceId,
                Name = initialName,
                UpdatedAt = observedB!.UpdatedAt,
                IsDeleted = false,
                Topics = observedB.Topics,
            },
            ct);

        await serviceA.UpdateDocumentAsync(
            new ReplicatedWorkspace
            {
                Id = workspaceId,
                Name = winnerName,
                UpdatedAt = DateTimeOffset.UtcNow,
                IsDeleted = false,
                Topics = observedA!.Topics,
            },
            ct);
        await serviceA.SaveChangesAsync(ct);

        Func<Task> saveB = () => serviceB.SaveChangesAsync(ct);
        var ex = await saveB.Should().ThrowAsync<DocumentConcurrencyException>();
        ex.Which.ConflictingDocumentIds.Should().Contain(workspaceId);
        publisherB.PublishedDocuments.Should().BeEmpty();

        await using var verifyScope = _testContext.Factory.Services.CreateAsyncScope();
        var verifyContext = verifyScope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        var persisted = await verifyContext.Workspaces
            .AsNoTracking()
            .SingleAsync(w => w.ReplicatedDocumentId == workspaceId, ct);
        persisted.Name.Should().Be(winnerName);
    }

    [Fact]
    public async Task TenantScopedGetBaseEntityQuery_ShouldIsolateTimestampStampingAndDuplicateKeyHandling()
    {
        _testContext = new TestScenarioBuilder().Build();
        var ct = _testContext.CancellationToken;
        var connectionString = Environment.GetEnvironmentVariable(ConfigKeys.DbConnectionString)
                               ?? throw new InvalidOperationException($"The '{ConfigKeys.DbConnectionString}' env variable must be set.");

        var tenantA = Guid.NewGuid();
        var tenantB = Guid.NewGuid();
        var sharedDoc1 = Provider.Sql.Create();
        var sharedDoc2 = Provider.Sql.Create();
        var initialTimestamp = new DateTimeOffset(2025, 1, 1, 0, 0, 0, TimeSpan.Zero);

        await using (var setupContext = new CompositeKeyTenantDbContext(connectionString))
        {
            await setupContext.Database.ExecuteSqlRawAsync(
                """
                IF OBJECT_ID(N'[dbo].[CompositeTenantTestItems]', N'U') IS NULL
                CREATE TABLE [dbo].[CompositeTenantTestItems] (
                    [TenantId] uniqueidentifier NOT NULL,
                    [ReplicatedDocumentId] uniqueidentifier NOT NULL,
                    [Payload] nvarchar(100) NOT NULL,
                    [UpdatedAt] datetimeoffset(7) NOT NULL,
                    [IsDeleted] bit NOT NULL,
                    [RowVersion] rowversion NOT NULL,
                    CONSTRAINT [PK_CompositeTenantTestItems] PRIMARY KEY ([TenantId], [ReplicatedDocumentId])
                );
                """,
                ct);
        }

        try
        {
            await using (var seedContext = new CompositeKeyTenantDbContext(connectionString))
            {
                seedContext.Items.AddRange(
                    new CompositeKeyTenantEntity { TenantId = tenantA, ReplicatedDocumentId = sharedDoc1, Payload = "tenantA-1", UpdatedAt = initialTimestamp, IsDeleted = false },
                    new CompositeKeyTenantEntity { TenantId = tenantA, ReplicatedDocumentId = sharedDoc2, Payload = "tenantA-2", UpdatedAt = initialTimestamp, IsDeleted = false },
                    new CompositeKeyTenantEntity { TenantId = tenantB, ReplicatedDocumentId = sharedDoc1, Payload = "tenantB-1", UpdatedAt = initialTimestamp, IsDeleted = false },
                    new CompositeKeyTenantEntity { TenantId = tenantB, ReplicatedDocumentId = sharedDoc2, Payload = "tenantB-2", UpdatedAt = initialTimestamp, IsDeleted = false });
                await seedContext.SaveChangesAsync(ct);
            }

            DateTimeOffset tenantADoc1UpdatedAt;
            byte[] tenantADoc1RowVersion;
            DateTimeOffset tenantADoc2UpdatedAt;
            byte[] tenantADoc2RowVersion;

            await using (var snapshotContext = new CompositeKeyTenantDbContext(connectionString))
            {
                var a1 = await snapshotContext.Items.AsNoTracking().SingleAsync(x => x.TenantId == tenantA && x.ReplicatedDocumentId == sharedDoc1, ct);
                var a2 = await snapshotContext.Items.AsNoTracking().SingleAsync(x => x.TenantId == tenantA && x.ReplicatedDocumentId == sharedDoc2, ct);
                tenantADoc1UpdatedAt = a1.UpdatedAt;
                tenantADoc1RowVersion = a1.RowVersion.ToArray();
                tenantADoc2UpdatedAt = a2.UpdatedAt;
                tenantADoc2RowVersion = a2.RowVersion.ToArray();
            }

            await using (var tenantBContext = new CompositeKeyTenantDbContext(connectionString))
            {
                var publisher = new RecordingEventPublisher();
                var serviceB = new CompositeKeyTenantDocumentService(tenantBContext, publisher, tenantB);

                var doc1 = await serviceB.GetDocumentByIdAsync(sharedDoc1, ct);
                doc1.Should().NotBeNull();
                await serviceB.UpdateDocumentAsync(
                    new BrokenReplicatedDocument { Id = sharedDoc1, UpdatedAt = DateTimeOffset.UtcNow, IsDeleted = false },
                    ct);
                await serviceB.SaveChangesAsync(ct);

                await serviceB.GetDocumentByIdAsync(sharedDoc1, ct);
                await serviceB.GetDocumentByIdAsync(sharedDoc2, ct);
                await serviceB.UpdateDocumentAsync(
                    new BrokenReplicatedDocument { Id = sharedDoc1, UpdatedAt = DateTimeOffset.UtcNow, IsDeleted = false },
                    ct);
                await serviceB.UpdateDocumentAsync(
                    new BrokenReplicatedDocument { Id = sharedDoc2, UpdatedAt = DateTimeOffset.UtcNow, IsDeleted = false },
                    ct);
                await serviceB.SaveChangesAsync(ct);
            }

            await using (var verifyContext = new CompositeKeyTenantDbContext(connectionString))
            {
                var a1After = await verifyContext.Items.AsNoTracking().SingleAsync(x => x.TenantId == tenantA && x.ReplicatedDocumentId == sharedDoc1, ct);
                var a2After = await verifyContext.Items.AsNoTracking().SingleAsync(x => x.TenantId == tenantA && x.ReplicatedDocumentId == sharedDoc2, ct);
                var b1After = await verifyContext.Items.AsNoTracking().SingleAsync(x => x.TenantId == tenantB && x.ReplicatedDocumentId == sharedDoc1, ct);
                var b2After = await verifyContext.Items.AsNoTracking().SingleAsync(x => x.TenantId == tenantB && x.ReplicatedDocumentId == sharedDoc2, ct);

                a1After.UpdatedAt.Should().Be(tenantADoc1UpdatedAt);
                a1After.RowVersion.Should().Equal(tenantADoc1RowVersion);
                a2After.UpdatedAt.Should().Be(tenantADoc2UpdatedAt);
                a2After.RowVersion.Should().Equal(tenantADoc2RowVersion);
                b1After.UpdatedAt.Should().BeAfter(initialTimestamp);
                b2After.UpdatedAt.Should().BeAfter(initialTimestamp);
            }
        }
        finally
        {
            await using var cleanupContext = new CompositeKeyTenantDbContext(connectionString);
            await cleanupContext.Items
                .Where(x => x.TenantId == tenantA || x.TenantId == tenantB)
                .ExecuteDeleteAsync(ct);
        }

        await _testContext.DisposeAsync();

        var hiddenDocId = Provider.Sql.Create();
        _testContext = new TestScenarioBuilder()
            .ConfigureServices(services =>
            {
                services.RemoveAll<IDocumentService<ReplicatedWorkspace>>();
                services.AddScoped<IDocumentService<ReplicatedWorkspace>>(sp =>
                    new TenantFilteredWorkspaceService(
                        sp.GetRequiredService<LiveDocsDbContext>(),
                        sp.GetRequiredService<IEventPublisher>(),
                        hiddenDocId));
            })
            .Build();

        await using (var seedScope = _testContext.Factory.Services.CreateAsyncScope())
        {
            var dbContext = seedScope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
            dbContext.Workspaces.Add(new Workspace
            {
                Id = Provider.Sql.Create(),
                ReplicatedDocumentId = hiddenDocId,
                Name = $"hidA-{Guid.NewGuid():N}"[..24],
                UpdatedAt = DateTimeOffset.UtcNow,
                IsDeleted = false,
                Topics = [new Topic { Name = hiddenDocId.ToString("D") }],
            });
            await dbContext.SaveChangesAsync(_testContext.CancellationToken);
        }

        var (visibleWorkspace, _) = await _testContext.HttpClient.CreateWorkspaceAsync(_testContext.CancellationToken);
        var visibleId = visibleWorkspace.Id!.Value;
        var visibleOriginalName = visibleWorkspace.Name!.Value;
        var visibleTopics = visibleWorkspace.Topics?.Value ?? [visibleId.ToString("D")];

        var tenantPush = await PostPushWorkspaceAsync(
        [
            new
            {
                assumedMasterState = (object?)null,
                newDocumentState = new
                {
                    id = hiddenDocId,
                    name = $"hidB-{Guid.NewGuid():N}"[..24],
                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                    isDeleted = false,
                    topics = new[] { hiddenDocId.ToString("D") },
                },
            },
            new
            {
                assumedMasterState = new
                {
                    id = visibleId,
                    name = visibleOriginalName,
                    updatedAt = visibleWorkspace.UpdatedAt!.Value.ToUniversalTime().ToString("O"),
                    isDeleted = visibleWorkspace.IsDeleted!.Value,
                    topics = visibleTopics,
                },
                newDocumentState = new
                {
                    id = visibleId,
                    name = $"visB-{Guid.NewGuid():N}"[..24],
                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                    isDeleted = false,
                    topics = visibleTopics,
                },
            },
        ],
        allowNonSuccessStatus: true);

        tenantPush.TopLevelErrorCount.Should().BeGreaterThan(0, tenantPush.RawBody);
        tenantPush.RawBody.Should().Contain("An error occurred while saving the entity changes");
        tenantPush.Conflicts.Should().BeEmpty();

        await using var verifyVisibleScope = _testContext.Factory.Services.CreateAsyncScope();
        var verifyVisibleContext = verifyVisibleScope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        var visibleAfter = await verifyVisibleContext.Workspaces
            .AsNoTracking()
            .SingleAsync(w => w.ReplicatedDocumentId == visibleId, _testContext.CancellationToken);
        visibleAfter.Name.Should().Be(visibleOriginalName);
    }

    [Fact]
    public async Task RcsiDatabaseHelpers_InsideActiveTransaction_ShouldEnlistReadCheckAndRejectEnable()
    {
        _testContext = new TestScenarioBuilder().Build();
        var ct = _testContext.CancellationToken;
        var connectionString = Environment.GetEnvironmentVariable(ConfigKeys.DbConnectionString)
                               ?? throw new InvalidOperationException($"The '{ConfigKeys.DbConnectionString}' env variable must be set.");

        var options = new DbContextOptionsBuilder<LiveDocsDbContext>()
            .UseSqlServer(connectionString)
            .Options;

        await using var dbContext = new LiveDocsDbContext(options);
        await using var transaction = await dbContext.Database.BeginTransactionAsync(ct);

        var isEnabled = await dbContext.Database.IsReadCommittedSnapshotEnabledAsync(ct);
        isEnabled.Should().BeTrue();

        Func<Task> enableInTransaction = () => dbContext.Database.EnableReadCommittedSnapshotAsync(ct);
        await enableInTransaction.Should().ThrowAsync<InvalidOperationException>()
            .WithMessage("*active database transaction*");

        await transaction.RollbackAsync(ct);
    }

    [Fact]
    public void SqlServerReplicationFunctions_DirectInvocationOutsideEfCoreQuery_ShouldThrowNotSupportedException()
    {
        Action sysDateTimeOffset = () => _ = SqlServerReplicationFunctions.SysDateTimeOffset();
        sysDateTimeOffset.Should().Throw<NotSupportedException>()
            .WithMessage("*ConfigureSqlServerReplication*");

        Action rowVersionCompare = () => _ = SqlServerReplicationFunctions.IsRowVersionBeforeMinActive([1, 2, 3, 4, 5, 6, 7, 8]);
        rowVersionCompare.Should().Throw<NotSupportedException>()
            .WithMessage("*ConfigureSqlServerReplication*");
    }

    [Fact]
    public void ModelBuilderConfigurationAndValidation_ShouldCoverUniqueIndexCreationAndAllFailClosedChecks()
    {
        // 1. Entity with surrogate PK and NO unique constraint on ReplicatedDocumentId: ConfigureSqlServerReplication creates unique index.
        using (var autoIndexContext = new AutoUniqueIndexDbContext())
        {
            var entityType = autoIndexContext.Model.FindEntityType(typeof(EntityWithoutRowVersionAttribute))!;
            entityType.GetIndexes().Should().ContainSingle(i =>
                i.IsUnique
                && i.Properties.Count == 1
                && string.Equals(i.Properties[0].Name, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId), StringComparison.Ordinal));
            Action validate = () => autoIndexContext.ValidateSqlServerReplicationModel();
            validate.Should().NotThrow();
        }

        // 2. Entity with surrogate PK and an EXISTING unique index on ReplicatedDocumentId: preserves without adding a duplicate.
        using (var existingIndexContext = new ExistingUniqueIndexDbContext())
        {
            var entityType = existingIndexContext.Model.FindEntityType(typeof(EntityWithoutRowVersionAttribute))!;
            entityType.GetIndexes().Should().ContainSingle(i =>
                i.IsUnique
                && i.Properties.Count == 1
                && string.Equals(i.Properties[0].Name, nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId), StringComparison.Ordinal));
            Action validate = () => existingIndexContext.ValidateSqlServerReplicationModel();
            validate.Should().NotThrow();
        }

        // 3. Entity ignoring RowVersion fails closed on ValidateSqlServerReplicationModel.
        using (var ignoredRowVersionContext = new IgnoredRowVersionDbContext())
        {
            Action validate = () => ignoredRowVersionContext.ValidateSqlServerReplicationModel();
            validate.Should().Throw<InvalidOperationException>()
                .WithMessage("*does not map property 'RowVersion'*");
        }

        // 4. Entity with IsConcurrencyToken=true but ValueGenerated=Never fails closed.
        using (var concurrencyOnlyContext = new ConcurrencyOnlyRowVersionDbContext())
        {
            Action validate = () => concurrencyOnlyContext.ValidateSqlServerReplicationModel();
            validate.Should().Throw<InvalidOperationException>()
                .WithMessage("*ValueGenerated=Never*rowversion*");
        }

        // 5. Unmapped entity fails closed on ValidateSqlServerReplicatedEntity<TEntity>.
        using (var emptyContext = new EmptyModelWithoutFunctionsDbContext())
        {
            Action validateEntity = () => emptyContext.Model.ValidateSqlServerReplicatedEntity<EntityWithTimestampAttribute>();
            validateEntity.Should().Throw<InvalidOperationException>()
                .WithMessage("*is not mapped in the EF Core model*");

            // 6. Empty model without DbFunctions fails closed referencing "the EF Core model".
            Action validateEmptyModel = () => emptyContext.ValidateSqlServerReplicationModel();
            validateEmptyModel.Should().Throw<InvalidOperationException>()
                .WithMessage("*the EF Core model*ConfigureSqlServerReplication*");
        }
    }

    [Fact]
    public async Task RcsiDatabaseHelpers_OnDatabaseWithRcsiDisabled_ShouldEnableRcsiForClosedAndOpenConnections()
    {
        _testContext = new TestScenarioBuilder().Build();
        var ct = _testContext.CancellationToken;
        var baseConnectionString = Environment.GetEnvironmentVariable(ConfigKeys.DbConnectionString)
                                   ?? throw new InvalidOperationException($"The '{ConfigKeys.DbConnectionString}' env variable must be set.");

        var tempDbName = $"RxDBDotNet_RcsiTest_{Guid.NewGuid():N}";
        var masterBuilder = new SqlConnectionStringBuilder(baseConnectionString) { InitialCatalog = "master" };
        var tempDbBuilder = new SqlConnectionStringBuilder(baseConnectionString) { InitialCatalog = tempDbName };

        await using (var masterConn = new SqlConnection(masterBuilder.ConnectionString))
        {
            await masterConn.OpenAsync(ct);
            await using var createCmd = masterConn.CreateCommand();
            createCmd.CommandText = "DECLARE @sql nvarchar(max) = N'CREATE DATABASE ' + QUOTENAME(@dbName) + N';'; EXEC sp_executesql @sql;";
            createCmd.Parameters.Add(new SqlParameter("@dbName", SqlDbType.NVarChar, 128) { Value = tempDbName });
            await createCmd.ExecuteNonQueryAsync(ct);
        }

        try
        {
            var tempOptions = new DbContextOptionsBuilder<LiveDocsDbContext>()
                .UseSqlServer(tempDbBuilder.ConnectionString)
                .Options;

            // 1. Fresh database has RCSI disabled; EnableReadCommittedSnapshotAsync enables it on a closed connection.
            await using (var dbContext = new LiveDocsDbContext(tempOptions))
            {
                (await dbContext.Database.IsReadCommittedSnapshotEnabledAsync(ct)).Should().BeFalse();
                await dbContext.Database.EnableReadCommittedSnapshotAsync(ct);
                (await dbContext.Database.IsReadCommittedSnapshotEnabledAsync(ct)).Should().BeTrue();
                dbContext.Database.GetDbConnection().State.Should().Be(ConnectionState.Closed);
            }

            // 2. Disable RCSI, open connection explicitly, and verify EnableReadCommittedSnapshotAsync preserves open connection.
            await using (var masterConn = new SqlConnection(masterBuilder.ConnectionString))
            {
                await masterConn.OpenAsync(ct);
                await using var disableCmd = masterConn.CreateCommand();
                disableCmd.CommandText = "DECLARE @sql nvarchar(max) = N'ALTER DATABASE ' + QUOTENAME(@dbName) + N' SET READ_COMMITTED_SNAPSHOT OFF WITH ROLLBACK IMMEDIATE;'; EXEC sp_executesql @sql;";
                disableCmd.Parameters.Add(new SqlParameter("@dbName", SqlDbType.NVarChar, 128) { Value = tempDbName });
                await disableCmd.ExecuteNonQueryAsync(ct);
            }

            await using (var openDbContext = new LiveDocsDbContext(tempOptions))
            {
                await openDbContext.Database.OpenConnectionAsync(ct);
                (await openDbContext.Database.IsReadCommittedSnapshotEnabledAsync(ct)).Should().BeFalse();

                await openDbContext.Database.EnableReadCommittedSnapshotAsync(ct);

                openDbContext.Database.GetDbConnection().State.Should().Be(ConnectionState.Open);
                (await openDbContext.Database.IsReadCommittedSnapshotEnabledAsync(ct)).Should().BeTrue();
            }
        }
        finally
        {
            SqlConnection.ClearAllPools();
            await using var masterConn = new SqlConnection(masterBuilder.ConnectionString);
            await masterConn.OpenAsync(CancellationToken.None);
            await using var dropCmd = masterConn.CreateCommand();
            dropCmd.CommandText = "DECLARE @sql nvarchar(max) = N'ALTER DATABASE ' + QUOTENAME(@dbName) + N' SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE ' + QUOTENAME(@dbName) + N';'; EXEC sp_executesql @sql;";
            dropCmd.Parameters.Add(new SqlParameter("@dbName", SqlDbType.NVarChar, 128) { Value = tempDbName });
            await dropCmd.ExecuteNonQueryAsync(CancellationToken.None);
        }
    }

    [Fact]
    public async Task SqlServerDocumentService_UpdateOrDeleteMissingDocument_ShouldThrowDocumentConcurrencyException()
    {
        _testContext = new TestScenarioBuilder().Build();
        var ct = _testContext.CancellationToken;
        var connectionString = Environment.GetEnvironmentVariable(ConfigKeys.DbConnectionString)
                               ?? throw new InvalidOperationException($"The '{ConfigKeys.DbConnectionString}' env variable must be set.");

        var options = new DbContextOptionsBuilder<LiveDocsDbContext>()
            .UseSqlServer(connectionString)
            .Options;

        await using var dbContext = new LiveDocsDbContext(options);
        var publisher = new RecordingEventPublisher();
        var service = new WorkspaceService(dbContext, publisher);
        var missingId = Provider.Sql.Create();
        var missingDoc = new ReplicatedWorkspace
        {
            Id = missingId,
            Name = $"miss-{Guid.NewGuid():N}"[..24],
            UpdatedAt = DateTimeOffset.UtcNow,
            IsDeleted = false,
            Topics = [missingId.ToString("D")],
        };

        Func<Task<ReplicatedWorkspace>> updateMissing = () => service.UpdateDocumentAsync(missingDoc, ct);
        var updateEx = await updateMissing.Should().ThrowAsync<DocumentConcurrencyException>();
        updateEx.Which.ConflictingDocumentIds.Should().ContainSingle().Which.Should().Be(missingId);

        Func<Task<ReplicatedWorkspace>> deleteMissing = () => service.MarkAsDeletedAsync(missingDoc, ct);
        var deleteEx = await deleteMissing.Should().ThrowAsync<DocumentConcurrencyException>();
        deleteEx.Which.ConflictingDocumentIds.Should().ContainSingle().Which.Should().Be(missingId);
    }

    [Fact]
    public async Task SqlServerDocumentService_StandaloneNoOpSaveAndRepeatedTouchWithoutPriorGet_ShouldCommitCleanly()
    {
        _testContext = new TestScenarioBuilder().Build();
        var ct = _testContext.CancellationToken;
        var (workspace, _) = await _testContext.HttpClient.CreateWorkspaceAsync(ct);
        var workspaceId = workspace.Id!.Value;
        var connectionString = Environment.GetEnvironmentVariable(ConfigKeys.DbConnectionString)
                               ?? throw new InvalidOperationException($"The '{ConfigKeys.DbConnectionString}' env variable must be set.");

        var options = new DbContextOptionsBuilder<LiveDocsDbContext>()
            .UseSqlServer(connectionString)
            .Options;

        await using var dbContext = new LiveDocsDbContext(options);
        var publisher = new RecordingEventPublisher();
        var service = new WorkspaceService(dbContext, publisher);

        // 1. Standalone SaveChangesAsync with zero touched replicated entities is a clean no-op.
        await service.SaveChangesAsync(ct);
        publisher.PublishedDocuments.Should().BeEmpty();

        // 2. Standalone UpdateDocumentAsync WITHOUT prior GetDocumentByIdAsync, touched twice before SaveChangesAsync,
        // deduplicates touched entities and publishes a single post-commit event.
        var firstName = $"upd1-{Guid.NewGuid():N}"[..24];
        var secondName = $"upd2-{Guid.NewGuid():N}"[..24];
        await service.UpdateDocumentAsync(
            new ReplicatedWorkspace
            {
                Id = workspaceId,
                Name = firstName,
                UpdatedAt = DateTimeOffset.UtcNow,
                IsDeleted = false,
                Topics = [workspaceId.ToString("D")],
            },
            ct);
        await service.UpdateDocumentAsync(
            new ReplicatedWorkspace
            {
                Id = workspaceId,
                Name = secondName,
                UpdatedAt = DateTimeOffset.UtcNow,
                IsDeleted = false,
                Topics = [workspaceId.ToString("D")],
            },
            ct);

        await service.SaveChangesAsync(ct);

        publisher.PublishedDocuments.Should().ContainSingle(d => d.Id == workspaceId);
        var persisted = await dbContext.Workspaces
            .AsNoTracking()
            .SingleAsync(w => w.ReplicatedDocumentId == workspaceId, ct);
        persisted.Name.Should().Be(secondName);
    }

    [Fact]
    public async Task SqlServerDocumentService_NonDuplicateSqlAndUpdateUniqueConstraintAndVisibilityAndRollbackErrors_ShouldFailClosed()
    {
        _testContext = new TestScenarioBuilder().Build();
        var ct = _testContext.CancellationToken;
        var (workspaceA, _) = await _testContext.HttpClient.CreateWorkspaceAsync(ct);
        var (workspaceB, _) = await _testContext.HttpClient.CreateWorkspaceAsync(ct);
        var connectionString = Environment.GetEnvironmentVariable(ConfigKeys.DbConnectionString)
                               ?? throw new InvalidOperationException($"The '{ConfigKeys.DbConnectionString}' env variable must be set.");

        // 1. Push UPDATE colliding with Workspace A's unique Name (SQL 2601 with _addedDocumentIds.Count == 0).
        var updateCollision = await PostPushWorkspaceAsync(
        [
            new
            {
                assumedMasterState = new
                {
                    id = workspaceB.Id!.Value,
                    name = workspaceB.Name!.Value,
                    updatedAt = workspaceB.UpdatedAt!.Value.ToUniversalTime().ToString("O"),
                    isDeleted = workspaceB.IsDeleted!.Value,
                    topics = workspaceB.Topics?.Value ?? [workspaceB.Id!.Value.ToString("D")],
                },
                newDocumentState = new
                {
                    id = workspaceB.Id!.Value,
                    name = workspaceA.Name!.Value,
                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                    isDeleted = false,
                    topics = workspaceB.Topics?.Value ?? [workspaceB.Id!.Value.ToString("D")],
                },
            },
        ],
        allowNonSuccessStatus: true);

        updateCollision.TopLevelErrorCount.Should().BeGreaterThan(0, updateCollision.RawBody);
        updateCollision.RawBody.Should().Contain("An error occurred while saving the entity changes");
        updateCollision.Conflicts.Should().BeEmpty();

        // 2. Non-duplicate SQL Server DbUpdateException (SQL 2628 string truncation on nvarchar(30) Name).
        var overlongId = Provider.Sql.Create();
        var nonDuplicateSqlError = await PostPushWorkspaceAsync(
        [
            new
            {
                assumedMasterState = (object?)null,
                newDocumentState = new
                {
                    id = overlongId,
                    name = new string('x', 45),
                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                    isDeleted = false,
                    topics = new[] { overlongId.ToString("D") },
                },
            },
        ],
        allowNonSuccessStatus: true);

        nonDuplicateSqlError.TopLevelErrorCount.Should().BeGreaterThan(0, nonDuplicateSqlError.RawBody);
        nonDuplicateSqlError.RawBody.Should().Contain("An error occurred while saving the entity changes");
        nonDuplicateSqlError.Conflicts.Should().BeEmpty();

        // 3. Non-SqlException DbUpdateException + rollback throwing (SafeRollbackAsync swallows rollback error and preserves original exception).
        var faultCommandInterceptor = new NonSqlInsertFailureInterceptor();
        var faultTransactionInterceptor = new RollbackThrowingTransactionInterceptor();
        var faultOptions = new DbContextOptionsBuilder<LiveDocsDbContext>()
            .UseSqlServer(connectionString)
            .AddInterceptors(faultCommandInterceptor, faultTransactionInterceptor)
            .Options;

        await using (var faultDbContext = new LiveDocsDbContext(faultOptions))
        {
            var publisher = new RecordingEventPublisher();
            var service = new WorkspaceService(faultDbContext, publisher);
            var docId = Provider.Sql.Create();
            await service.CreateDocumentAsync(
                new ReplicatedWorkspace
                {
                    Id = docId,
                    Name = $"nsql-{Guid.NewGuid():N}"[..24],
                    UpdatedAt = DateTimeOffset.UtcNow,
                    IsDeleted = false,
                    Topics = [docId.ToString("D")],
                },
                ct);

            faultCommandInterceptor.Arm();
            faultTransactionInterceptor.Arm();

            Func<Task> save = () => service.SaveChangesAsync(ct);
            var dbEx = await save.Should().ThrowAsync<DbUpdateException>();
            dbEx.Which.InnerException.Should().BeOfType<InvalidOperationException>()
                .Which.Message.Should().Contain("Simulated non-SQL persistence failure");
            publisher.PublishedDocuments.Should().BeEmpty();
        }

        // 4. Multi-entity batch where GetBaseEntityQuery() hides one created entity fails closed and rolls back.
        var hiddenDocId = Provider.Sql.Create();
        var visibleDocId = Provider.Sql.Create();
        var plainOptions = new DbContextOptionsBuilder<LiveDocsDbContext>()
            .UseSqlServer(connectionString)
            .Options;

        await using (var tenantDbContext = new LiveDocsDbContext(plainOptions))
        {
            var publisher = new RecordingEventPublisher();
            var service = new TenantFilteredWorkspaceService(tenantDbContext, publisher, hiddenDocId);
            await service.CreateDocumentAsync(
                new ReplicatedWorkspace
                {
                    Id = visibleDocId,
                    Name = $"visM-{Guid.NewGuid():N}"[..24],
                    UpdatedAt = DateTimeOffset.UtcNow,
                    IsDeleted = false,
                    Topics = [visibleDocId.ToString("D")],
                },
                ct);
            await service.CreateDocumentAsync(
                new ReplicatedWorkspace
                {
                    Id = hiddenDocId,
                    Name = $"hidM-{Guid.NewGuid():N}"[..24],
                    UpdatedAt = DateTimeOffset.UtcNow,
                    IsDeleted = false,
                    Topics = [hiddenDocId.ToString("D")],
                },
                ct);

            Func<Task> save = () => service.SaveChangesAsync(ct);
            await save.Should().ThrowAsync<InvalidOperationException>()
                .WithMessage("*not visible through GetBaseEntityQuery()*");
            publisher.PublishedDocuments.Should().BeEmpty();
        }

        await using (var verifyContext = new LiveDocsDbContext(plainOptions))
        {
            (await verifyContext.Workspaces.AsNoTracking().AnyAsync(w => w.ReplicatedDocumentId == visibleDocId || w.ReplicatedDocumentId == hiddenDocId, ct))
                .Should().BeFalse("failed multi-entity visibility stamp must roll back the entire batch");
        }
    }

    [Fact]
    public async Task DocumentConcurrencyException_WhenConflictingIdsEmptyAndDocumentMissing_ShouldFailClosed()
    {
        var throwOnceFlag = new ThrowOnceState();
        _testContext = new TestScenarioBuilder()
            .ConfigureServices(services =>
            {
                services.AddSingleton(throwOnceFlag);
                services.AddScoped<WorkspaceService>();
                services.RemoveAll<IDocumentService<ReplicatedWorkspace>>();
                services.AddScoped<IDocumentService<ReplicatedWorkspace>>(sp =>
                    new EmptyIdsConcurrencyWorkspaceService(
                        sp.GetRequiredService<WorkspaceService>(),
                        sp.GetRequiredService<ThrowOnceState>()));
            })
            .Build();

        var missingId = Provider.Sql.Create();
        throwOnceFlag.Arm(missingId);

        var result = await PostPushWorkspaceAsync(
        [
            new
            {
                assumedMasterState = (object?)null,
                newDocumentState = new
                {
                    id = missingId,
                    name = $"missE-{Guid.NewGuid():N}"[..24],
                    updatedAt = DateTimeOffset.UtcNow.ToString("O"),
                    isDeleted = false,
                    topics = new[] { missingId.ToString("D") },
                },
            },
        ],
        allowNonSuccessStatus: true);

        result.TopLevelErrorCount.Should().BeGreaterThan(0, result.RawBody);
        result.Conflicts.Should().BeEmpty();
    }

    private async Task<PushOutcome> PostPushWorkspaceAsync(
        IReadOnlyList<object?> pushRows,
        bool allowNonSuccessStatus = false)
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
        if (!allowNonSuccessStatus)
        {
            response.IsSuccessStatusCode.Should().BeTrue($"GraphQL endpoint returned {(int)response.StatusCode}: {rawBody}");
        }

        using var json = JsonDocument.Parse(rawBody);
        var topLevelErrorCount = json.RootElement.TryGetProperty("errors", out var topErrors) && topErrors.ValueKind == JsonValueKind.Array
            ? topErrors.GetArrayLength()
            : 0;

        if (!json.RootElement.TryGetProperty("data", out var dataElement)
            || dataElement.ValueKind != JsonValueKind.Object
            || !dataElement.TryGetProperty("pushWorkspace", out var payload)
            || payload.ValueKind != JsonValueKind.Object)
        {
            return new PushOutcome(rawBody, topLevelErrorCount, 0, []);
        }

        var payloadErrorCount = payload.TryGetProperty("errors", out var payloadErrors) && payloadErrors.ValueKind == JsonValueKind.Array
            ? payloadErrors.GetArrayLength()
            : 0;

        var conflicts = payload.GetProperty("workspace")
            .EnumerateArray()
            .Select(ParseWorkspace)
            .ToList();

        return new PushOutcome(rawBody, topLevelErrorCount, payloadErrorCount, conflicts);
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
        response.IsSuccessStatusCode.Should().BeTrue($"GraphQL endpoint returned {(int)response.StatusCode}: {rawBody}");

        using var json = JsonDocument.Parse(rawBody);
        json.RootElement.TryGetProperty("errors", out _).Should()
            .BeFalse($"expected clean pullWorkspace response, got: {rawBody}");

        var pull = json.RootElement.GetProperty("data").GetProperty("pullWorkspace");
        var documents = pull.GetProperty("documents")
            .EnumerateArray()
            .Select(ParseWorkspace)
            .ToList();

        var cp = pull.GetProperty("checkpoint");
        var lastIdRaw = cp.GetProperty("lastDocumentId").GetString();
        var updatedAtRaw = cp.GetProperty("updatedAt").GetString();

        var parsedCheckpoint = new PullCheckpoint(
            string.IsNullOrEmpty(lastIdRaw) ? null : Guid.Parse(lastIdRaw),
            updatedAtRaw,
            string.IsNullOrEmpty(updatedAtRaw) ? null : DateTimeOffset.Parse(updatedAtRaw, CultureInfo.InvariantCulture));

        return new PullOutcome(documents, parsedCheckpoint);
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

    private sealed record PushOutcome(
        string RawBody,
        int TopLevelErrorCount,
        int PayloadErrorCount,
        IReadOnlyList<WorkspaceSnapshot> Conflicts);

    private sealed record PullCheckpoint(Guid? LastDocumentId, string? UpdatedAtRaw, DateTimeOffset? UpdatedAt);

    private sealed record PullOutcome(IReadOnlyList<WorkspaceSnapshot> Documents, PullCheckpoint Checkpoint);

    private sealed class TwoPartyRaceCoordinator
    {
        private readonly TaskCompletionSource _bothRead = new(TaskCreationOptions.RunContinuationsAsynchronously);
        private readonly TaskCompletionSource _firstWriterFinished = new(TaskCreationOptions.RunContinuationsAsynchronously);
        private Guid? _targetDocumentId;
        private int _participantCount;
        private int _firstWriterClaimed;

        public int BarrierParticipantCount => Volatile.Read(ref _participantCount);

        public void ArmForDocument(Guid documentId)
        {
            _targetDocumentId = documentId;
        }

        public void Disarm()
        {
            _targetDocumentId = null;
            _bothRead.TrySetResult();
            _firstWriterFinished.TrySetResult();
        }

        public bool IsTarget(Guid documentId) => _targetDocumentId == documentId;

        public async Task<int> ArriveAfterGetDocumentByIdAsync(Guid documentId, CancellationToken cancellationToken)
        {
            if (_targetDocumentId != documentId)
            {
                return 0;
            }

            var slot = Interlocked.Increment(ref _participantCount);
            if (slot == 2)
            {
                _bothRead.TrySetResult();
            }

            await _bothRead.Task.WaitAsync(TimeSpan.FromSeconds(5), cancellationToken);
            return slot;
        }

        public async Task<bool> WaitForTurnBeforeWriteAsync(Guid documentId, CancellationToken cancellationToken)
        {
            if (_targetDocumentId != documentId)
            {
                return false;
            }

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

    private sealed class SynchronizedWorkspaceService(
        WorkspaceService inner,
        TwoPartyRaceCoordinator coordinator) : IDocumentService<ReplicatedWorkspace>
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

        public async Task<ReplicatedWorkspace> CreateDocumentAsync(
            ReplicatedWorkspace document,
            CancellationToken cancellationToken)
        {
            if (await coordinator.WaitForTurnBeforeWriteAsync(document.Id, cancellationToken))
            {
                _isFirstWriter = true;
            }

            return await inner.CreateDocumentAsync(document, cancellationToken);
        }

        public async Task<ReplicatedWorkspace> UpdateDocumentAsync(
            ReplicatedWorkspace document,
            CancellationToken cancellationToken)
        {
            if (await coordinator.WaitForTurnBeforeWriteAsync(document.Id, cancellationToken))
            {
                _isFirstWriter = true;
            }

            return await inner.UpdateDocumentAsync(document, cancellationToken);
        }

        public async Task<ReplicatedWorkspace> MarkAsDeletedAsync(
            ReplicatedWorkspace document,
            CancellationToken cancellationToken)
        {
            if (await coordinator.WaitForTurnBeforeWriteAsync(document.Id, cancellationToken))
            {
                _isFirstWriter = true;
            }

            return await inner.MarkAsDeletedAsync(document, cancellationToken);
        }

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

    private sealed class ThrowOnceState
    {
        private Guid _targetId;
        private int _remainingThrows;

        public void Arm(Guid documentId)
        {
            _targetId = documentId;
            Interlocked.Exchange(ref _remainingThrows, 1);
        }

        public bool TryConsumeThrow(out Guid documentId)
        {
            if (Interlocked.Decrement(ref _remainingThrows) == 0)
            {
                documentId = _targetId;
                return true;
            }

            documentId = Guid.Empty;
            return false;
        }
    }

    private sealed class AbaConcurrencyWorkspaceService(
        WorkspaceService inner,
        ThrowOnceState state) : IDocumentService<ReplicatedWorkspace>
    {
        public IQueryable<ReplicatedWorkspace> GetQueryableDocuments() => inner.GetQueryableDocuments();

        public Task<List<ReplicatedWorkspace>> ExecuteQueryAsync(
            IQueryable<ReplicatedWorkspace> query,
            CancellationToken cancellationToken) =>
            inner.ExecuteQueryAsync(query, cancellationToken);

        public Task<ReplicatedWorkspace?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken) =>
            inner.GetDocumentByIdAsync(id, cancellationToken);

        public Task<ReplicatedWorkspace> CreateDocumentAsync(ReplicatedWorkspace document, CancellationToken cancellationToken) =>
            inner.CreateDocumentAsync(document, cancellationToken);

        public Task<ReplicatedWorkspace> UpdateDocumentAsync(ReplicatedWorkspace document, CancellationToken cancellationToken) =>
            inner.UpdateDocumentAsync(document, cancellationToken);

        public Task<ReplicatedWorkspace> MarkAsDeletedAsync(ReplicatedWorkspace document, CancellationToken cancellationToken) =>
            inner.MarkAsDeletedAsync(document, cancellationToken);

        public bool AreDocumentsEqual(ReplicatedWorkspace document1, ReplicatedWorkspace document2) =>
            inner.AreDocumentsEqual(document1, document2);

        public Task SaveChangesAsync(CancellationToken cancellationToken) =>
            inner.SaveChangesAsync(cancellationToken);

        public Task<List<ReplicatedWorkspace>> ExecutePushAsync(
            Func<CancellationToken, Task<List<ReplicatedWorkspace>>> pushAction,
            CancellationToken cancellationToken)
        {
            if (state.TryConsumeThrow(out var documentId))
            {
                throw new DocumentConcurrencyException("Simulated ABA race.", [documentId]);
            }

            return inner.ExecutePushAsync(pushAction, cancellationToken);
        }
    }

    private sealed class BrokenReplicatedDocument : IReplicatedDocument
    {
        public Guid Id { get; init; }
        public DateTimeOffset UpdatedAt { get; set; }
        public bool IsDeleted { get; init; }
        public List<string>? Topics { get; init; }
    }

    private sealed class EntityWithoutRowVersionAttribute : ISqlServerReplicatedEntity
    {
        public Guid Id { get; init; }
        public Guid ReplicatedDocumentId { get; init; }
        public DateTimeOffset UpdatedAt { get; set; }
        public bool IsDeleted { get; set; }

        [SuppressMessage("Performance", "CA1819:Properties should not return arrays", Justification = "Test entity.")]
        public byte[] RowVersion { get; set; } = [];
    }

    private sealed class EntityWithTimestampAttribute : ISqlServerReplicatedEntity
    {
        public Guid Id { get; init; }
        public Guid ReplicatedDocumentId { get; init; }
        public DateTimeOffset UpdatedAt { get; set; }
        public bool IsDeleted { get; set; }

        [Timestamp]
        [SuppressMessage("Performance", "CA1819:Properties should not return arrays", Justification = "Test entity.")]
        public byte[] RowVersion { get; set; } = [];
    }

    private sealed class MissingRowVersionDbContext : DbContext
    {
        public DbSet<EntityWithoutRowVersionAttribute> Items => Set<EntityWithoutRowVersionAttribute>();

        protected override void OnConfiguring(DbContextOptionsBuilder optionsBuilder)
        {
            optionsBuilder.UseSqlServer("Server=127.0.0.1,1445;Database=ValidationTestDb;TrustServerCertificate=True");
        }

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            modelBuilder
                .UseSqlServerReplicationFunctions()
                .Entity<EntityWithoutRowVersionAttribute>(entity =>
                {
                    entity.HasKey(e => e.Id);
                    entity.HasAlternateKey(e => e.ReplicatedDocumentId);
                });
        }
    }

    private sealed class WrongColumnTypeRowVersionDbContext : DbContext
    {
        public DbSet<EntityWithoutRowVersionAttribute> Items => Set<EntityWithoutRowVersionAttribute>();

        protected override void OnConfiguring(DbContextOptionsBuilder optionsBuilder)
        {
            optionsBuilder.UseSqlServer("Server=127.0.0.1,1445;Database=ValidationTestDb;TrustServerCertificate=True");
        }

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            modelBuilder
                .UseSqlServerReplicationFunctions()
                .Entity<EntityWithoutRowVersionAttribute>(entity =>
                {
                    entity.HasKey(e => e.Id);
                    entity.HasAlternateKey(e => e.ReplicatedDocumentId);
                    entity.Property(e => e.RowVersion)
                        .IsConcurrencyToken()
                        .ValueGeneratedOnAddOrUpdate()
                        .HasColumnType("varbinary(8)");
                });
        }
    }

    private sealed class MissingFunctionsDbContext : DbContext
    {
        public DbSet<EntityWithTimestampAttribute> Items => Set<EntityWithTimestampAttribute>();

        protected override void OnConfiguring(DbContextOptionsBuilder optionsBuilder)
        {
            optionsBuilder.UseSqlServer("Server=127.0.0.1,1445;Database=ValidationTestDb;TrustServerCertificate=True");
        }

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            modelBuilder.Entity<EntityWithTimestampAttribute>(entity =>
            {
                entity.HasKey(e => e.Id);
                entity.HasAlternateKey(e => e.ReplicatedDocumentId);
            });
        }
    }

    private sealed class MissingRowVersionDocumentService(
        MissingRowVersionDbContext dbContext,
        IEventPublisher eventPublisher)
        : SqlServerDocumentService<MissingRowVersionDbContext, EntityWithoutRowVersionAttribute, BrokenReplicatedDocument>(
            dbContext,
            eventPublisher)
    {
        protected override IQueryable<BrokenReplicatedDocument> ProjectToDocuments(
            IQueryable<EntityWithoutRowVersionAttribute> query) =>
            query.Select(e => new BrokenReplicatedDocument
            {
                Id = e.ReplicatedDocumentId,
                UpdatedAt = e.UpdatedAt,
                IsDeleted = e.IsDeleted,
            });

        protected override BrokenReplicatedDocument MapToDocument(EntityWithoutRowVersionAttribute entityToMap) =>
            new()
            {
                Id = entityToMap.ReplicatedDocumentId,
                UpdatedAt = entityToMap.UpdatedAt,
                IsDeleted = entityToMap.IsDeleted,
            };

        protected override EntityWithoutRowVersionAttribute Update(
            BrokenReplicatedDocument updatedDocument,
            EntityWithoutRowVersionAttribute entityToUpdate) =>
            entityToUpdate;

        protected override Task<EntityWithoutRowVersionAttribute> CreateAsync(
            BrokenReplicatedDocument newDocument,
            CancellationToken cancellationToken) =>
            Task.FromResult(new EntityWithoutRowVersionAttribute
            {
                Id = Guid.NewGuid(),
                ReplicatedDocumentId = newDocument.Id,
                UpdatedAt = newDocument.UpdatedAt,
                IsDeleted = newDocument.IsDeleted,
            });
    }

    private sealed class MissingFunctionsDocumentService(
        MissingFunctionsDbContext dbContext,
        IEventPublisher eventPublisher)
        : SqlServerDocumentService<MissingFunctionsDbContext, EntityWithTimestampAttribute, BrokenReplicatedDocument>(
            dbContext,
            eventPublisher)
    {
        protected override IQueryable<BrokenReplicatedDocument> ProjectToDocuments(
            IQueryable<EntityWithTimestampAttribute> query) =>
            query.Select(e => new BrokenReplicatedDocument
            {
                Id = e.ReplicatedDocumentId,
                UpdatedAt = e.UpdatedAt,
                IsDeleted = e.IsDeleted,
            });

        protected override BrokenReplicatedDocument MapToDocument(EntityWithTimestampAttribute entityToMap) =>
            new()
            {
                Id = entityToMap.ReplicatedDocumentId,
                UpdatedAt = entityToMap.UpdatedAt,
                IsDeleted = entityToMap.IsDeleted,
            };

        protected override EntityWithTimestampAttribute Update(
            BrokenReplicatedDocument updatedDocument,
            EntityWithTimestampAttribute entityToUpdate) =>
            entityToUpdate;

        protected override Task<EntityWithTimestampAttribute> CreateAsync(
            BrokenReplicatedDocument newDocument,
            CancellationToken cancellationToken) =>
            Task.FromResult(new EntityWithTimestampAttribute
            {
                Id = Guid.NewGuid(),
                ReplicatedDocumentId = newDocument.Id,
                UpdatedAt = newDocument.UpdatedAt,
                IsDeleted = newDocument.IsDeleted,
            });
    }

    private sealed class EmptyIdsConcurrencyWorkspaceService(
        WorkspaceService inner,
        ThrowOnceState state) : IDocumentService<ReplicatedWorkspace>
    {
        public IQueryable<ReplicatedWorkspace> GetQueryableDocuments() => inner.GetQueryableDocuments();

        public Task<List<ReplicatedWorkspace>> ExecuteQueryAsync(
            IQueryable<ReplicatedWorkspace> query,
            CancellationToken cancellationToken) =>
            inner.ExecuteQueryAsync(query, cancellationToken);

        public Task<ReplicatedWorkspace?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken) =>
            inner.GetDocumentByIdAsync(id, cancellationToken);

        public Task<ReplicatedWorkspace> CreateDocumentAsync(ReplicatedWorkspace document, CancellationToken cancellationToken) =>
            inner.CreateDocumentAsync(document, cancellationToken);

        public Task<ReplicatedWorkspace> UpdateDocumentAsync(ReplicatedWorkspace document, CancellationToken cancellationToken) =>
            inner.UpdateDocumentAsync(document, cancellationToken);

        public Task<ReplicatedWorkspace> MarkAsDeletedAsync(ReplicatedWorkspace document, CancellationToken cancellationToken) =>
            inner.MarkAsDeletedAsync(document, cancellationToken);

        public bool AreDocumentsEqual(ReplicatedWorkspace document1, ReplicatedWorkspace document2) =>
            inner.AreDocumentsEqual(document1, document2);

        public Task SaveChangesAsync(CancellationToken cancellationToken) =>
            inner.SaveChangesAsync(cancellationToken);

        public Task<List<ReplicatedWorkspace>> ExecutePushAsync(
            Func<CancellationToken, Task<List<ReplicatedWorkspace>>> pushAction,
            CancellationToken cancellationToken)
        {
            if (state.TryConsumeThrow(out _))
            {
                throw new DocumentConcurrencyException("Simulated ABA race without explicit IDs.");
            }

            return inner.ExecutePushAsync(pushAction, cancellationToken);
        }
    }

    private sealed class RecordingEventPublisher : IEventPublisher
    {
        public List<IReplicatedDocument> PublishedDocuments { get; } = [];

        public Task PublishDocumentChangedEventAsync<TDocument>(
            TDocument changedDocument,
            CancellationToken cancellationToken)
            where TDocument : IReplicatedDocument
        {
            PublishedDocuments.Add(changedDocument);
            return Task.CompletedTask;
        }
    }

    private sealed class TransientFailureCommandInterceptor : DbCommandInterceptor
    {
        private int _armTransient;
        private int _armTerminal;
        private int _armTransientSelect;
        private int _armTerminalSelect;
        private int _injectedFailures;

        public int InjectedFailures => Volatile.Read(ref _injectedFailures);

        public void ArmTransientOnNextSysDateTimeOffset()
        {
            Interlocked.Exchange(ref _armTransient, 1);
        }

        public void ArmTerminalOnNextSysDateTimeOffset()
        {
            Interlocked.Exchange(ref _armTerminal, 1);
        }

        public void ArmTransientOnNextSelectLookup()
        {
            Interlocked.Exchange(ref _armTransientSelect, 1);
        }

        public void ArmTerminalOnNextSelectLookup()
        {
            Interlocked.Exchange(ref _armTerminalSelect, 1);
        }

        public override ValueTask<InterceptionResult<int>> NonQueryExecutingAsync(
            DbCommand command,
            CommandEventData eventData,
            InterceptionResult<int> result,
            CancellationToken cancellationToken = default)
        {
            if (command.CommandText.Contains("SYSDATETIMEOFFSET()", StringComparison.OrdinalIgnoreCase))
            {
                if (Interlocked.Exchange(ref _armTransient, 0) == 1)
                {
                    Interlocked.Increment(ref _injectedFailures);
                    throw new TimeoutException("Simulated transient SQL failure during timestamp stamping.");
                }

                if (Interlocked.Exchange(ref _armTerminal, 0) == 1)
                {
                    throw new InvalidOperationException("Simulated terminal failure during timestamp stamping.");
                }
            }

            return base.NonQueryExecutingAsync(command, eventData, result, cancellationToken);
        }

        public override ValueTask<InterceptionResult<DbDataReader>> ReaderExecutingAsync(
            DbCommand command,
            CommandEventData eventData,
            InterceptionResult<DbDataReader> result,
            CancellationToken cancellationToken = default)
        {
            if (command.CommandText.Contains("SELECT", StringComparison.OrdinalIgnoreCase)
                && !command.CommandText.Contains("INSERT", StringComparison.OrdinalIgnoreCase)
                && !command.CommandText.Contains("UPDATE", StringComparison.OrdinalIgnoreCase))
            {
                if (Interlocked.Exchange(ref _armTransientSelect, 0) == 1)
                {
                    Interlocked.Increment(ref _injectedFailures);
                    throw new TimeoutException("Simulated transient SQL failure during duplicate-key lookup.");
                }

                if (Interlocked.Exchange(ref _armTerminalSelect, 0) == 1)
                {
                    throw new InvalidOperationException("Simulated terminal failure during duplicate-key lookup.");
                }
            }

            return base.ReaderExecutingAsync(command, eventData, result, cancellationToken);
        }
    }

    private sealed class TransientFailureTransactionInterceptor : DbTransactionInterceptor
    {
        private int _armTransient;
        private int _injectedFailures;

        public int InjectedFailures => Volatile.Read(ref _injectedFailures);

        public void ArmTransientOnNextCommit()
        {
            Interlocked.Exchange(ref _armTransient, 1);
        }

        public override ValueTask<InterceptionResult> TransactionCommittingAsync(
            DbTransaction transaction,
            TransactionEventData eventData,
            InterceptionResult result,
            CancellationToken cancellationToken = default)
        {
            if (Interlocked.Exchange(ref _armTransient, 0) == 1)
            {
                Interlocked.Increment(ref _injectedFailures);
                throw new TimeoutException("Simulated transient SQL failure during transaction commit.");
            }

            return base.TransactionCommittingAsync(transaction, eventData, result, cancellationToken);
        }
    }

    private sealed class NoOpUpdateWorkspaceService(
        LiveDocsDbContext dbContext,
        IEventPublisher eventPublisher)
        : WorkspaceService(dbContext, eventPublisher)
    {
        protected override Workspace Update(ReplicatedWorkspace updatedDocument, Workspace entityToUpdate)
        {
            return entityToUpdate;
        }
    }

    private sealed class TenantFilteredWorkspaceService(
        LiveDocsDbContext dbContext,
        IEventPublisher eventPublisher,
        Guid hiddenDocumentId)
        : WorkspaceService(dbContext, eventPublisher)
    {
        protected override IQueryable<Workspace> GetBaseEntityQuery()
        {
            return DbContext.Workspaces.Where(w => w.ReplicatedDocumentId != hiddenDocumentId);
        }
    }

    private sealed class CompositeKeyTenantEntity : ISqlServerReplicatedEntity
    {
        public Guid TenantId { get; init; }
        public Guid ReplicatedDocumentId { get; init; }
        public required string Payload { get; set; }
        public DateTimeOffset UpdatedAt { get; set; }
        public bool IsDeleted { get; set; }

        [Timestamp]
        [SuppressMessage("Performance", "CA1819:Properties should not return arrays", Justification = "Test entity.")]
        public byte[] RowVersion { get; set; } = [];
    }

    private sealed class CompositeKeyTenantDbContext(string connectionString) : DbContext
    {
        public DbSet<CompositeKeyTenantEntity> Items => Set<CompositeKeyTenantEntity>();

        protected override void OnConfiguring(DbContextOptionsBuilder optionsBuilder)
        {
            optionsBuilder.UseSqlServer(connectionString);
        }

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            modelBuilder
                .UseSqlServerReplicationFunctions()
                .Entity<CompositeKeyTenantEntity>(entity =>
                {
                    entity.ToTable("CompositeTenantTestItems", "dbo");
                    entity.HasKey(e => new { e.TenantId, e.ReplicatedDocumentId });
                    entity.Property(e => e.Payload).HasMaxLength(100).IsRequired();
                    entity.Property(e => e.UpdatedAt).HasColumnType("datetimeoffset(7)").IsRequired();
                    entity.Property(e => e.RowVersion).IsRowVersion().IsRequired();
                });
        }
    }

    private sealed class AutoUniqueIndexDbContext : DbContext
    {
        public DbSet<EntityWithoutRowVersionAttribute> Items => Set<EntityWithoutRowVersionAttribute>();

        protected override void OnConfiguring(DbContextOptionsBuilder optionsBuilder)
        {
            optionsBuilder.UseSqlServer("Server=127.0.0.1,1445;Database=ValidationTestDb;TrustServerCertificate=True");
        }

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            modelBuilder.Entity<EntityWithoutRowVersionAttribute>(entity => entity.HasKey(e => e.Id));
            modelBuilder.ConfigureSqlServerReplication();
        }
    }

    private sealed class ExistingUniqueIndexDbContext : DbContext
    {
        public DbSet<EntityWithoutRowVersionAttribute> Items => Set<EntityWithoutRowVersionAttribute>();

        protected override void OnConfiguring(DbContextOptionsBuilder optionsBuilder)
        {
            optionsBuilder.UseSqlServer("Server=127.0.0.1,1445;Database=ValidationTestDb;TrustServerCertificate=True");
        }

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            modelBuilder.Entity<EntityWithoutRowVersionAttribute>(entity =>
            {
                entity.HasKey(e => e.Id);
                entity.HasIndex(e => e.ReplicatedDocumentId).IsUnique();
            });
            modelBuilder.ConfigureSqlServerReplication();
        }
    }

    private sealed class IgnoredRowVersionDbContext : DbContext
    {
        public DbSet<EntityWithoutRowVersionAttribute> Items => Set<EntityWithoutRowVersionAttribute>();

        protected override void OnConfiguring(DbContextOptionsBuilder optionsBuilder)
        {
            optionsBuilder.UseSqlServer("Server=127.0.0.1,1445;Database=ValidationTestDb;TrustServerCertificate=True");
        }

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            modelBuilder
                .UseSqlServerReplicationFunctions()
                .Entity<EntityWithoutRowVersionAttribute>(entity =>
                {
                    entity.HasKey(e => e.Id);
                    entity.Ignore(e => e.RowVersion);
                });
        }
    }

    private sealed class ConcurrencyOnlyRowVersionDbContext : DbContext
    {
        public DbSet<EntityWithoutRowVersionAttribute> Items => Set<EntityWithoutRowVersionAttribute>();

        protected override void OnConfiguring(DbContextOptionsBuilder optionsBuilder)
        {
            optionsBuilder.UseSqlServer("Server=127.0.0.1,1445;Database=ValidationTestDb;TrustServerCertificate=True");
        }

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            modelBuilder
                .UseSqlServerReplicationFunctions()
                .Entity<EntityWithoutRowVersionAttribute>(entity =>
                {
                    entity.HasKey(e => e.Id);
                    entity.Property(e => e.RowVersion)
                        .IsConcurrencyToken()
                        .ValueGeneratedNever()
                        .HasColumnType("rowversion");
                });
        }
    }

    private sealed class EmptyModelWithoutFunctionsDbContext : DbContext
    {
        protected override void OnConfiguring(DbContextOptionsBuilder optionsBuilder)
        {
            optionsBuilder.UseSqlServer("Server=127.0.0.1,1445;Database=ValidationTestDb;TrustServerCertificate=True");
        }
    }

    private sealed class NonSqlInsertFailureInterceptor : DbCommandInterceptor
    {
        private int _armed;

        public void Arm()
        {
            Interlocked.Exchange(ref _armed, 1);
        }

        public override ValueTask<InterceptionResult<DbDataReader>> ReaderExecutingAsync(
            DbCommand command,
            CommandEventData eventData,
            InterceptionResult<DbDataReader> result,
            CancellationToken cancellationToken = default)
        {
            if (command.CommandText.Contains("INSERT INTO", StringComparison.OrdinalIgnoreCase)
                && Interlocked.Exchange(ref _armed, 0) == 1)
            {
                throw new InvalidOperationException("Simulated non-SQL persistence failure.");
            }

            return base.ReaderExecutingAsync(command, eventData, result, cancellationToken);
        }
    }

    private sealed class RollbackThrowingTransactionInterceptor : DbTransactionInterceptor
    {
        private int _armed;

        public void Arm()
        {
            Interlocked.Exchange(ref _armed, 1);
        }

        public override ValueTask<InterceptionResult> TransactionRollingBackAsync(
            DbTransaction transaction,
            TransactionEventData eventData,
            InterceptionResult result,
            CancellationToken cancellationToken = default)
        {
            if (Interlocked.Exchange(ref _armed, 0) == 1)
            {
                throw new InvalidOperationException("Simulated already-aborted SQL Server transaction rollback.");
            }

            return base.TransactionRollingBackAsync(transaction, eventData, result, cancellationToken);
        }
    }

    private sealed class CompositeKeyTenantDocumentService(
        CompositeKeyTenantDbContext dbContext,
        IEventPublisher eventPublisher,
        Guid tenantId)
        : SqlServerDocumentService<CompositeKeyTenantDbContext, CompositeKeyTenantEntity, BrokenReplicatedDocument>(
            dbContext,
            eventPublisher)
    {
        protected override IQueryable<CompositeKeyTenantEntity> GetBaseEntityQuery()
        {
            return DbContext.Items.Where(e => e.TenantId == tenantId);
        }

        protected override IQueryable<BrokenReplicatedDocument> ProjectToDocuments(
            IQueryable<CompositeKeyTenantEntity> query) =>
            query.Select(e => new BrokenReplicatedDocument
            {
                Id = e.ReplicatedDocumentId,
                UpdatedAt = e.UpdatedAt,
                IsDeleted = e.IsDeleted,
            });

        protected override BrokenReplicatedDocument MapToDocument(CompositeKeyTenantEntity entityToMap) =>
            new()
            {
                Id = entityToMap.ReplicatedDocumentId,
                UpdatedAt = entityToMap.UpdatedAt,
                IsDeleted = entityToMap.IsDeleted,
            };

        protected override CompositeKeyTenantEntity Update(
            BrokenReplicatedDocument updatedDocument,
            CompositeKeyTenantEntity entityToUpdate)
        {
            entityToUpdate.Payload = $"updated-{tenantId:N}"[..24];
            return entityToUpdate;
        }

        protected override Task<CompositeKeyTenantEntity> CreateAsync(
            BrokenReplicatedDocument newDocument,
            CancellationToken cancellationToken) =>
            Task.FromResult(new CompositeKeyTenantEntity
            {
                TenantId = tenantId,
                ReplicatedDocumentId = newDocument.Id,
                Payload = $"created-{tenantId:N}"[..24],
                UpdatedAt = newDocument.UpdatedAt,
                IsDeleted = newDocument.IsDeleted,
            });
    }
}
