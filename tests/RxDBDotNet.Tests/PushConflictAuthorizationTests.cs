using System;
using System.Collections.Generic;
using System.IdentityModel.Tokens.Jwt;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Claims;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using FluentAssertions;
using LiveDocs.GraphQLApi.Data;
using LiveDocs.GraphQLApi.Models.Entities;
using LiveDocs.GraphQLApi.Models.Replication;
using LiveDocs.GraphQLApi.Security;
using LiveDocs.GraphQLApi.Services;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Microsoft.IdentityModel.Tokens;
using RT.Comb;
using RxDBDotNet.Services;
using RxDBDotNet.Tests.Setup;
using RxDBDotNet.Tests.Utils;

namespace RxDBDotNet.Tests;

[Collection("DockerSetup")]
public sealed class PushConflictAuthorizationTests : IAsyncLifetime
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
    public async Task AuthenticatedCallerLackingReadPolicy_PushingConflict_ShouldDenyWithoutReadingOrDisclosingDocument()
    {
        // Arrange
        var callLog = new DocumentServiceCallLog();
        _testContext = BuildWorkspaceScenario(
            callLog,
            configureSecurity: options => options.Security.RequirePolicyToRead("IsSystemAdmin"));

        var sensitiveName = $"sec-conflict-{Guid.NewGuid():N}"[..28];
        var existing = await SeedWorkspaceAsync(sensitiveName);
        var caller = await _testContext.CreateUserAsync(existing, UserRole.StandardUser, _testContext.CancellationToken);

        callLog.Reset();

        // Act: push assumedMasterState = null against existing document ID to probe conflict disclosure.
        var (rawBody, json) = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = CreateWorkspaceInput(existing.ReplicatedDocumentId, $"probe-{Guid.NewGuid():N}"[..20]),
                },
            ],
            caller.JwtAccessToken);
        using var _ = json;

        // Assert
        AssertMappedPushError(json, "UnauthorizedAccessError");
        callLog.GetDocumentByIdCalls.Should().Be(0, "Operation.Read must fail closed before reading stored state");
        callLog.TotalMutatingCalls.Should().Be(0);
        rawBody.Should().NotContain(sensitiveName, "stored document fields must never leak to callers lacking Operation.Read");
    }

    [Fact]
    public async Task AuthenticatedCallerLackingReadPolicy_PushingNonConflictCreate_ShouldDenyWithoutPersisting()
    {
        // Arrange
        var callLog = new DocumentServiceCallLog();
        _testContext = BuildWorkspaceScenario(
            callLog,
            configureSecurity: options => options.Security.RequirePolicyToRead("IsSystemAdmin"));

        var seedWorkspace = await _testContext.CreateWorkspaceAsync(_testContext.CancellationToken);
        var caller = await _testContext.CreateUserAsync(seedWorkspace, UserRole.StandardUser, _testContext.CancellationToken);

        var candidateId = Provider.Sql.Create();
        var candidateName = $"create-{Guid.NewGuid():N}"[..24];
        callLog.Reset();

        // Act
        var (_, json) = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = CreateWorkspaceInput(candidateId, candidateName),
                },
            ],
            caller.JwtAccessToken);
        using var _ = json;

        // Assert
        AssertMappedPushError(json, "UnauthorizedAccessError");
        callLog.GetDocumentByIdCalls.Should().Be(0);
        callLog.TotalMutatingCalls.Should().Be(0);

        await using var scope = _testContext.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        var persisted = await dbContext.Workspaces
            .AsNoTracking()
            .SingleOrDefaultAsync(w => w.ReplicatedDocumentId == candidateId, _testContext.CancellationToken);
        persisted.Should().BeNull("unauthorized caller must not persist a create");
    }

    [Fact]
    public async Task AuthenticatedCallerLackingReadPolicy_PushingNonConflictUpdate_ShouldDenyWithoutPersisting()
    {
        // Arrange
        var callLog = new DocumentServiceCallLog();
        _testContext = BuildWorkspaceScenario(
            callLog,
            configureSecurity: options => options.Security.RequirePolicyToRead("IsSystemAdmin"));

        var originalName = $"orig-{Guid.NewGuid():N}"[..22];
        var existing = await SeedWorkspaceAsync(originalName);
        var caller = await _testContext.CreateUserAsync(existing, UserRole.StandardUser, _testContext.CancellationToken);

        callLog.Reset();

        // Act
        var (_, json) = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = ToWorkspaceInput(existing),
                    newDocumentState = CreateWorkspaceInput(
                        existing.ReplicatedDocumentId,
                        $"mutated-{Guid.NewGuid():N}"[..24],
                        existing.Topics.ConvertAll(t => t.Name)),
                },
            ],
            caller.JwtAccessToken);
        using var _ = json;

        // Assert
        AssertMappedPushError(json, "UnauthorizedAccessError");
        callLog.GetDocumentByIdCalls.Should().Be(0);
        callLog.TotalMutatingCalls.Should().Be(0);

        await using var scope = _testContext.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        var persisted = await dbContext.Workspaces
            .AsNoTracking()
            .SingleAsync(w => w.ReplicatedDocumentId == existing.ReplicatedDocumentId, _testContext.CancellationToken);
        persisted.Name.Should().Be(originalName);
    }

    [Fact]
    public async Task UnauthenticatedCaller_PushingConflict_ShouldFailWithAuthenticationErrorAndZeroReads()
    {
        // Arrange
        var callLog = new DocumentServiceCallLog();
        _testContext = BuildWorkspaceScenario(
            callLog,
            configureSecurity: options => options.Security.RequirePolicyToRead("IsWorkspaceAdmin"));

        var sensitiveName = $"sec-anon-{Guid.NewGuid():N}"[..26];
        var existing = await SeedWorkspaceAsync(sensitiveName);

        callLog.Reset();

        // Act: no Authorization header.
        var (rawBody, json) = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = CreateWorkspaceInput(existing.ReplicatedDocumentId, $"anon-{Guid.NewGuid():N}"[..20]),
                },
            ],
            bearerToken: null);
        using var _ = json;

        // Assert
        AssertMappedPushError(json, "AuthenticationError");
        callLog.GetDocumentByIdCalls.Should().Be(0);
        callLog.TotalMutatingCalls.Should().Be(0);
        rawBody.Should().NotContain(sensitiveName);
    }

    [Fact]
    public async Task CallerLackingReadPolicy_PushingEmptyBatch_ShouldBeDeniedBeforeEarlyReturn()
    {
        // Arrange
        var callLog = new DocumentServiceCallLog();
        _testContext = BuildWorkspaceScenario(
            callLog,
            configureSecurity: options => options.Security.RequirePolicyToRead("IsSystemAdmin"));

        var existing = await _testContext.CreateWorkspaceAsync(_testContext.CancellationToken);
        var caller = await _testContext.CreateUserAsync(existing, UserRole.StandardUser, _testContext.CancellationToken);

        callLog.Reset();

        // Act
        var (_, json) = await PostPushWorkspaceAsync([], caller.JwtAccessToken);
        using var _ = json;

        // Assert
        AssertMappedPushError(json, "UnauthorizedAccessError");
        callLog.GetDocumentByIdCalls.Should().Be(0);
        callLog.TotalMutatingCalls.Should().Be(0);
    }

    [Fact]
    public async Task MixedOperationBatch_WhenCreateAllowedAndDeleteDenied_ShouldExecuteZeroMutatingServiceCalls()
    {
        // Arrange: WorkspaceAdmin may Read and Create, but Delete requires SystemAdmin.
        var callLog = new DocumentServiceCallLog();
        _testContext = BuildWorkspaceScenario(
            callLog,
            configureSecurity: options => options.Security
                .RequirePolicyToRead("IsWorkspaceAdmin")
                .RequirePolicyToCreate("IsWorkspaceAdmin")
                .RequirePolicyToDelete("IsSystemAdmin"));

        var existingToDelete = await SeedWorkspaceAsync($"keep-{Guid.NewGuid():N}"[..22]);
        var workspaceAdmin = await _testContext.CreateUserAsync(existingToDelete, UserRole.WorkspaceAdmin, _testContext.CancellationToken);

        var newWorkspaceId = Provider.Sql.Create();
        var newWorkspaceName = $"new-{Guid.NewGuid():N}"[..22];
        callLog.Reset();

        // Act: batch mixes [Create(A), Delete(B)].
        var (_, json) = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = CreateWorkspaceInput(newWorkspaceId, newWorkspaceName),
                },
                new
                {
                    assumedMasterState = ToWorkspaceInput(existingToDelete),
                    newDocumentState = CreateWorkspaceInput(
                        existingToDelete.ReplicatedDocumentId,
                        existingToDelete.Name,
                        existingToDelete.Topics.ConvertAll(t => t.Name),
                        isDeleted: true),
                },
            ],
            workspaceAdmin.JwtAccessToken);
        using var _ = json;

        // Assert: NoPartialBatchWrite guarantees zero mutating service calls before rejecting the unauthorized Delete.
        AssertMappedPushError(json, "UnauthorizedAccessError");
        callLog.CreateDocumentCalls.Should().Be(0, "mixed batch authorization must run upfront before CreateDocumentAsync");
        callLog.UpdateDocumentCalls.Should().Be(0);
        callLog.MarkAsDeletedCalls.Should().Be(0);
        callLog.SaveChangesCalls.Should().Be(0);

        await using var scope = _testContext.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        (await dbContext.Workspaces.AsNoTracking().AnyAsync(w => w.ReplicatedDocumentId == newWorkspaceId, _testContext.CancellationToken))
            .Should().BeFalse("Create(A) must not be persisted when Delete(B) is unauthorized");
        (await dbContext.Workspaces.AsNoTracking().SingleAsync(w => w.ReplicatedDocumentId == existingToDelete.ReplicatedDocumentId, _testContext.CancellationToken))
            .IsDeleted.Should().BeFalse();
    }

    [Fact]
    public async Task StackedPoliciesOnSameOperation_ShouldRequireEveryConfiguredPolicy()
    {
        // Arrange: stack two distinct policies on Operation.Read and two on Operation.Create.
        var callLog = new DocumentServiceCallLog();
        _testContext = BuildWorkspaceScenario(
            callLog,
            configureSecurity: options => options.Security
                .RequirePolicyToRead("PolicyA")
                .RequirePolicyToRead("PolicyB")
                .RequirePolicyToCreate("PolicyA")
                .RequirePolicyToCreate("PolicyC"),
            configureServices: services =>
            {
                services.AddAuthorizationBuilder()
                    .AddPolicy("PolicyA", policy => policy.RequireClaim("perm", "a"))
                    .AddPolicy("PolicyB", policy => policy.RequireClaim("perm", "b"))
                    .AddPolicy("PolicyC", policy => policy.RequireClaim("perm", "c"));
            });

        var existingName = $"stack-{Guid.NewGuid():N}"[..24];
        var existing = await SeedWorkspaceAsync(existingName);

        var tokenOnlyA = CreateCustomClaimToken("a");
        var tokenOnlyB = CreateCustomClaimToken("b");
        var tokenAAndB = CreateCustomClaimToken("a", "b");
        var tokenAllThree = CreateCustomClaimToken("a", "b", "c");

        // Act & Assert 1: has PolicyA only (missing second stacked Read policy PolicyB) -> denied with zero reads.
        callLog.Reset();
        var (rawBodyA, jsonA) = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = CreateWorkspaceInput(existing.ReplicatedDocumentId, $"p1-{Guid.NewGuid():N}"[..20]),
                },
            ],
            tokenOnlyA);
        using (jsonA)
        {
            AssertMappedPushError(jsonA, "UnauthorizedAccessError");
            callLog.GetDocumentByIdCalls.Should().Be(0);
            rawBodyA.Should().NotContain(existingName);
        }

        // Act & Assert 2: has PolicyB only (missing first stacked Read policy PolicyA) -> denied with zero reads.
        callLog.Reset();
        var (_, jsonB) = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = CreateWorkspaceInput(existing.ReplicatedDocumentId, $"p2-{Guid.NewGuid():N}"[..20]),
                },
            ],
            tokenOnlyB);
        using (jsonB)
        {
            AssertMappedPushError(jsonB, "UnauthorizedAccessError");
            callLog.GetDocumentByIdCalls.Should().Be(0);
        }

        // Act & Assert 3: has PolicyA + PolicyB (passes Read, fails second stacked Create policy PolicyC) -> denied with zero writes.
        var deniedCreateId = Provider.Sql.Create();
        callLog.Reset();
        var (_, jsonAB) = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = CreateWorkspaceInput(deniedCreateId, $"p3-{Guid.NewGuid():N}"[..20]),
                },
            ],
            tokenAAndB);
        using (jsonAB)
        {
            AssertMappedPushError(jsonAB, "UnauthorizedAccessError");
            callLog.CreateDocumentCalls.Should().Be(0);
            callLog.SaveChangesCalls.Should().Be(0);
        }

        // Act & Assert 4: has PolicyA + PolicyB + PolicyC -> succeeds.
        var allowedCreateId = Provider.Sql.Create();
        callLog.Reset();
        var (_, jsonAll) = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = CreateWorkspaceInput(allowedCreateId, $"p4-{Guid.NewGuid():N}"[..20]),
                },
            ],
            tokenAllThree);
        using (jsonAll)
        {
            AssertCleanPushSuccess(jsonAll, expectedConflictCount: 0);
            callLog.CreateDocumentCalls.Should().Be(1);
            callLog.SaveChangesCalls.Should().Be(1);
        }
    }

    [Fact]
    public async Task AuthorizedCaller_ShouldSucceedOnNormalPushConflictPushAndStaleEditAgainstTombstone()
    {
        // Arrange
        var callLog = new DocumentServiceCallLog();
        _testContext = BuildWorkspaceScenario(
            callLog,
            configureSecurity: options => options.Security
                .RequirePolicyToRead("IsWorkspaceAdmin")
                .RequirePolicyToCreate("IsWorkspaceAdmin")
                .RequirePolicyToUpdate("IsWorkspaceAdmin")
                .RequirePolicyToDelete("IsWorkspaceAdmin"));

        var seedWorkspace = await SeedWorkspaceAsync($"auth-seed-{Guid.NewGuid():N}"[..26]);
        var admin = await _testContext.CreateUserAsync(seedWorkspace, UserRole.WorkspaceAdmin, _testContext.CancellationToken);

        // 1. Normal create push succeeds.
        var createdId = Provider.Sql.Create();
        var createdName = $"auth-ok-{Guid.NewGuid():N}"[..24];
        var (_, createJson) = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = CreateWorkspaceInput(createdId, createdName),
                },
            ],
            admin.JwtAccessToken);
        using (createJson)
        {
            AssertCleanPushSuccess(createJson, expectedConflictCount: 0);
        }

        // 2. Legitimate conflict push returns stored master document in non-null array.
        var (_, conflictJson) = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = (object?)null,
                    newDocumentState = CreateWorkspaceInput(seedWorkspace.ReplicatedDocumentId, $"alt-{Guid.NewGuid():N}"[..20]),
                },
            ],
            admin.JwtAccessToken);
        using (conflictJson)
        {
            var conflicts = AssertCleanPushSuccess(conflictJson, expectedConflictCount: 1);
            conflicts[0].GetProperty("id").GetGuid().Should().Be(seedWorkspace.ReplicatedDocumentId);
            conflicts[0].GetProperty("name").GetString().Should().Be(seedWorkspace.Name);
            conflicts[0].GetProperty("isDeleted").GetBoolean().Should().BeFalse();
        }

        // 3. Stale edit against server-soft-deleted document returns server tombstone (isDeleted = true).
        var liveSnapshot = ToWorkspaceInput(seedWorkspace);
        await SoftDeleteWorkspaceInDbAsync(seedWorkspace.ReplicatedDocumentId);

        var (_, tombstoneJson) = await PostPushWorkspaceAsync(
            [
                new
                {
                    assumedMasterState = liveSnapshot,
                    newDocumentState = CreateWorkspaceInput(
                        seedWorkspace.ReplicatedDocumentId,
                        $"stale-{Guid.NewGuid():N}"[..22],
                        seedWorkspace.Topics.ConvertAll(t => t.Name)),
                },
            ],
            admin.JwtAccessToken);
        using (tombstoneJson)
        {
            var conflicts = AssertCleanPushSuccess(tombstoneJson, expectedConflictCount: 1);
            conflicts[0].GetProperty("id").GetGuid().Should().Be(seedWorkspace.ReplicatedDocumentId);
            conflicts[0].GetProperty("isDeleted").GetBoolean().Should().BeTrue();
        }
    }

    private static TestContext BuildWorkspaceScenario(
        DocumentServiceCallLog callLog,
        Action<RxDBDotNet.Configuration.DocumentOptions<ReplicatedWorkspace>> configureSecurity,
        Action<IServiceCollection>? configureServices = null)
    {
        return new TestScenarioBuilder()
            .WithAuthorization()
            .ConfigureServices(services =>
            {
                services.AddSingleton(callLog);
                services.AddScoped<WorkspaceService>();
                services.RemoveAll<IDocumentService<ReplicatedWorkspace>>();
                services.AddScoped<IDocumentService<ReplicatedWorkspace>>(sp =>
                    new SpyDocumentService<ReplicatedWorkspace>(
                        sp.GetRequiredService<WorkspaceService>(),
                        sp.GetRequiredService<DocumentServiceCallLog>()));
                configureServices?.Invoke(services);
            })
            .ConfigureReplicatedDocument(configureSecurity)
            .Build();
    }

    private async Task<Workspace> SeedWorkspaceAsync(string name)
    {
        var context = _testContext!;
        var truncatedUtcNow = TruncateToMilliseconds(DateTimeOffset.UtcNow);
        var workspace = new Workspace
        {
            Id = Provider.Sql.Create(),
            ReplicatedDocumentId = Guid.NewGuid(),
            Name = name,
            UpdatedAt = truncatedUtcNow,
            IsDeleted = false,
            Topics = [new Topic { Name = $"topic-{Guid.NewGuid():N}"[..18] }],
        };

        await using var scope = context.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        await dbContext.Workspaces.AddAsync(workspace, context.CancellationToken);
        await dbContext.SaveChangesAsync(context.CancellationToken);
        return workspace;
    }

    private async Task SoftDeleteWorkspaceInDbAsync(Guid replicatedDocumentId)
    {
        var context = _testContext!;
        await using var scope = context.Factory.Services.CreateAsyncScope();
        var dbContext = scope.ServiceProvider.GetRequiredService<LiveDocsDbContext>();
        var entity = await dbContext.Workspaces
            .SingleAsync(w => w.ReplicatedDocumentId == replicatedDocumentId, context.CancellationToken);
        entity.IsDeleted = true;
        entity.UpdatedAt = TruncateToMilliseconds(DateTimeOffset.UtcNow.AddSeconds(1));
        await dbContext.SaveChangesAsync(context.CancellationToken);
    }

    private async Task<(string RawBody, JsonDocument Json)> PostPushWorkspaceAsync(
        IReadOnlyList<object?> pushRows,
        string? bearerToken)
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

        if (!string.IsNullOrEmpty(bearerToken))
        {
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", bearerToken);
        }

        using var response = await context.HttpClient.SendAsync(request, context.CancellationToken);
        var rawBody = await response.Content.ReadAsStringAsync(context.CancellationToken);
        response.IsSuccessStatusCode.Should().BeTrue($"GraphQL endpoint returned {(int)response.StatusCode}: {rawBody}");

        var json = JsonDocument.Parse(rawBody);
        return (rawBody, json);
    }

    private static void AssertMappedPushError(JsonDocument json, string expectedErrorTypename)
    {
        json.RootElement.TryGetProperty("errors", out _).Should()
            .BeFalse($"expected mapped mutation error, got top-level errors: {json.RootElement.GetRawText()}");

        var payload = json.RootElement.GetProperty("data").GetProperty("pushWorkspace");
        var documents = payload.GetProperty("workspace");
        documents.ValueKind.Should().Be(JsonValueKind.Array, "RxDB requires push conflict arrays to be non-null even on errors");
        documents.GetArrayLength().Should().Be(0);

        var errors = payload.GetProperty("errors");
        errors.ValueKind.Should().Be(JsonValueKind.Array);
        errors.GetArrayLength().Should().Be(1);
        errors[0].GetProperty("__typename").GetString().Should().Be(expectedErrorTypename);
    }

    private static JsonElement AssertCleanPushSuccess(JsonDocument json, int expectedConflictCount)
    {
        json.RootElement.TryGetProperty("errors", out _).Should()
            .BeFalse($"expected clean GraphQL response, got: {json.RootElement.GetRawText()}");

        var payload = json.RootElement.GetProperty("data").GetProperty("pushWorkspace");
        payload.GetProperty("errors").ValueKind.Should().Be(JsonValueKind.Null);

        var documents = payload.GetProperty("workspace");
        documents.ValueKind.Should().Be(JsonValueKind.Array);
        documents.GetArrayLength().Should().Be(expectedConflictCount);
        return documents;
    }

    private static object CreateWorkspaceInput(
        Guid id,
        string name,
        IReadOnlyList<string>? topics = null,
        bool isDeleted = false,
        DateTimeOffset? updatedAt = null)
    {
        return new
        {
            id,
            name,
            updatedAt = (updatedAt ?? TruncateToMilliseconds(DateTimeOffset.UtcNow)).ToString("O"),
            isDeleted,
            topics = topics ?? [id.ToString()],
        };
    }

    private static object ToWorkspaceInput(Workspace workspace)
    {
        return new
        {
            id = workspace.ReplicatedDocumentId,
            name = workspace.Name,
            updatedAt = TruncateToMilliseconds(workspace.UpdatedAt).ToString("O"),
            isDeleted = workspace.IsDeleted,
            topics = workspace.Topics.ConvertAll(t => t.Name),
        };
    }

    private static DateTimeOffset TruncateToMilliseconds(DateTimeOffset value)
    {
        var utc = value.ToUniversalTime();
        return utc.AddTicks(-(utc.Ticks % TimeSpan.TicksPerMillisecond));
    }

    private static string CreateCustomClaimToken(params string[] permissions)
    {
        var claims = new List<Claim>
        {
            new(JwtRegisteredClaimNames.Sub, Guid.NewGuid().ToString("D")),
            new(JwtRegisteredClaimNames.Jti, Guid.NewGuid().ToString("D")),
        };
        foreach (var permission in permissions)
        {
            claims.Add(new Claim("perm", permission));
        }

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

    private sealed class DocumentServiceCallLog
    {
        private int _getDocumentByIdCalls;
        private int _createDocumentCalls;
        private int _updateDocumentCalls;
        private int _markAsDeletedCalls;
        private int _saveChangesCalls;

        public int GetDocumentByIdCalls => Volatile.Read(ref _getDocumentByIdCalls);

        public int CreateDocumentCalls => Volatile.Read(ref _createDocumentCalls);

        public int UpdateDocumentCalls => Volatile.Read(ref _updateDocumentCalls);

        public int MarkAsDeletedCalls => Volatile.Read(ref _markAsDeletedCalls);

        public int SaveChangesCalls => Volatile.Read(ref _saveChangesCalls);

        public int TotalMutatingCalls =>
            CreateDocumentCalls + UpdateDocumentCalls + MarkAsDeletedCalls + SaveChangesCalls;

        public void Reset()
        {
            Interlocked.Exchange(ref _getDocumentByIdCalls, 0);
            Interlocked.Exchange(ref _createDocumentCalls, 0);
            Interlocked.Exchange(ref _updateDocumentCalls, 0);
            Interlocked.Exchange(ref _markAsDeletedCalls, 0);
            Interlocked.Exchange(ref _saveChangesCalls, 0);
        }

        public void RecordGetById() => Interlocked.Increment(ref _getDocumentByIdCalls);

        public void RecordCreate() => Interlocked.Increment(ref _createDocumentCalls);

        public void RecordUpdate() => Interlocked.Increment(ref _updateDocumentCalls);

        public void RecordMarkAsDeleted() => Interlocked.Increment(ref _markAsDeletedCalls);

        public void RecordSaveChanges() => Interlocked.Increment(ref _saveChangesCalls);
    }

    private sealed class SpyDocumentService<TDocument>(
        IDocumentService<TDocument> inner,
        DocumentServiceCallLog callLog) : IDocumentService<TDocument>
        where TDocument : class, RxDBDotNet.Documents.IReplicatedDocument
    {
        public IQueryable<TDocument> GetQueryableDocuments() => inner.GetQueryableDocuments();

        public Task<List<TDocument>> ExecuteQueryAsync(IQueryable<TDocument> query, CancellationToken cancellationToken) =>
            inner.ExecuteQueryAsync(query, cancellationToken);

        public Task<TDocument?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken)
        {
            callLog.RecordGetById();
            return inner.GetDocumentByIdAsync(id, cancellationToken);
        }

        public Task<TDocument> CreateDocumentAsync(TDocument document, CancellationToken cancellationToken)
        {
            callLog.RecordCreate();
            return inner.CreateDocumentAsync(document, cancellationToken);
        }

        public Task<TDocument> UpdateDocumentAsync(TDocument document, CancellationToken cancellationToken)
        {
            callLog.RecordUpdate();
            return inner.UpdateDocumentAsync(document, cancellationToken);
        }

        public Task<TDocument> MarkAsDeletedAsync(TDocument document, CancellationToken cancellationToken)
        {
            callLog.RecordMarkAsDeleted();
            return inner.MarkAsDeletedAsync(document, cancellationToken);
        }

        public bool AreDocumentsEqual(TDocument document1, TDocument document2) =>
            inner.AreDocumentsEqual(document1, document2);

        public Task SaveChangesAsync(CancellationToken cancellationToken)
        {
            callLog.RecordSaveChanges();
            return inner.SaveChangesAsync(cancellationToken);
        }

        public Task<List<TDocument>> ExecutePushAsync(
            Func<CancellationToken, Task<List<TDocument>>> pushAction,
            CancellationToken cancellationToken) =>
            inner.ExecutePushAsync(pushAction, cancellationToken);
    }
}
