using System;
using System.Buffers.Binary;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Security.Claims;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using CsCheck;
using FluentAssertions;
using HotChocolate;
using HotChocolate.Execution;
using Microsoft.AspNetCore.Authorization;
using Microsoft.Extensions.DependencyInjection;
using RxDBDotNet.Documents;
using RxDBDotNet.Extensions;
using RxDBDotNet.Security;
using RxDBDotNet.Services;

namespace RxDBDotNet.Tests;

public sealed partial class ReplicationPropertyTests
{
    private const string PolicyReadA = "PropReadA";
    private const string PolicyReadB = "PropReadB";
    private const string PolicyCreateA = "PropCreateA";
    private const string PolicyCreateB = "PropCreateB";
    private const string PolicyUpdateA = "PropUpdateA";
    private const string PolicyUpdateB = "PropUpdateB";
    private const string PolicyDeleteA = "PropDeleteA";
    private const string PolicyDeleteB = "PropDeleteB";

    [GeneratedRegex(@"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{7}(?:Z|[+-]\d{2}:\d{2})$", RegexOptions.CultureInvariant | RegexOptions.ExplicitCapture, matchTimeoutMilliseconds: 1000)]
    private static partial Regex SevenDigitIso8601Regex();

    [Fact]
    public async Task CheckpointDateTimeType_ArbitraryDateTimeOffsets_ShouldSerializeSevenDigitsAndRoundTripLosslesslyViaGraphQL()
    {
        var store = new MutablePropertyDocStore();
        var services = new ServiceCollection();
        services.AddSingleton(store);
        services.AddSingleton<IDocumentService<PropertyDoc>>(new PropertyDocService(store));
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<PropertyDoc>()
            .AddInMemorySubscriptions();

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();

        // Mix boundary dates (min/max safe bounds, leap days) and arbitrary dates across years 1..9999,
        // arbitrary sub-millisecond ticks, and UTC + non-UTC offsets (including half/quarter-hour offsets).
        var offsetMinutesGen = Gen.OneOf(
            Gen.Const(0),
            Gen.Const(0),
            Gen.Const(-300),
            Gen.Const(330),
            Gen.Const(765),
            Gen.Int[-14 * 60, 14 * 60]);

        var subSecondTicksGen = Gen.OneOf(
            Gen.Const(0L),
            Gen.Const(1L),
            Gen.Const(3_000L),
            Gen.Const(4_900_045L),
            Gen.Const(9_999_999L),
            Gen.Long[0L, TimeSpan.TicksPerSecond - 1]);

        var baseDateGen = Gen.OneOf(
            Gen.Const(new DateTime(1, 1, 2, 0, 0, 0, DateTimeKind.Unspecified)),
            Gen.Const(new DateTime(2000, 2, 29, 23, 59, 59, DateTimeKind.Unspecified)),
            Gen.Const(new DateTime(2024, 2, 29, 12, 34, 56, DateTimeKind.Unspecified)),
            Gen.Const(new DateTime(9999, 12, 30, 23, 59, 59, DateTimeKind.Unspecified)),
            Gen.Int[1, 9998].Select(
                Gen.Int[1, 12],
                Gen.Int[1, 28],
                Gen.Int[0, 23],
                Gen.Int[0, 59],
                Gen.Int[0, 59],
                static (y, mo, d, h, mi, s) => new DateTime(y, mo, d, h, mi, s, DateTimeKind.Unspecified)));

        var dtoGen = baseDateGen.Select(
            subSecondTicksGen,
            offsetMinutesGen,
            static (dt, subTicks, offsetMin) =>
            {
                var offset = TimeSpan.FromMinutes(offsetMin);
                var withTicks = dt.AddTicks(subTicks);
                // Clamp away from DateTimeOffset UTC min/max overflow on year 1 / year 9999 boundaries.
                var utcTicks = withTicks.Ticks - offset.Ticks;
                if (utcTicks < DateTimeOffset.MinValue.Ticks || utcTicks > DateTimeOffset.MaxValue.Ticks)
                {
                    offset = TimeSpan.Zero;
                }

                return new DateTimeOffset(withTicks, offset);
            });

        var sawSubMillisecondTicks = 0;
        var sawUtcOffset = 0;
        var sawNonUtcOffset = 0;
        var sawLeapDay = 0;

        await dtoGen.SampleAsync(
            async dto =>
            {
                if (dto.Ticks % TimeSpan.TicksPerMillisecond != 0)
                {
                    sawSubMillisecondTicks++;
                }

                if (dto.Offset == TimeSpan.Zero)
                {
                    sawUtcOffset++;
                }
                else
                {
                    sawNonUtcOffset++;
                }

                if (dto.Month == 2 && dto.Day == 29)
                {
                    sawLeapDay++;
                }

                var doc = new PropertyDoc
                {
                    Id = Guid.NewGuid(),
                    Title = "cp-roundtrip",
                    Scope = "scope-a",
                    UpdatedAt = dto,
                    IsDeleted = false,
                    Topics = ["scope-a"],
                };
                store.Reset([doc]);

                // 1. Pull through the public GraphQL API and assert 7-digit checkpoint wire serialization.
                var pulled = await PullPropertyDocsAsync(executor, checkpoint: null, limit: 10, scopeFilter: null);
                pulled.Documents.Should().ContainSingle(d => d.Id == doc.Id);
                var serialized = pulled.CheckpointUpdatedAtRaw.Should().NotBeNull().And.Subject;
                SevenDigitIso8601Regex().IsMatch(serialized).Should()
                    .BeTrue($"serialized checkpoint '{serialized}' must have exact 7 fractional digits and valid offset");

                if (dto.Offset == TimeSpan.Zero)
                {
                    serialized.Should().EndWith("Z");
                }
                else
                {
                    serialized.Should().NotEndWith("Z");
                }

                var parsedWire = DateTimeOffset.Parse(serialized, CultureInfo.InvariantCulture);
                parsedWire.UtcTicks.Should().Be(dto.UtcTicks);
                parsedWire.Offset.Should().Be(dto.Offset);
                parsedWire.Should().BeExactly(dto);

                // 2. Echo serialized checkpoint back via GraphQL variables: must terminate cleanly and echo verbatim.
                var echoedByVar = await PullPropertyDocsAsync(
                    executor,
                    new Dictionary<string, object?>(StringComparer.Ordinal)
                    {
                        ["lastDocumentId"] = doc.Id.ToString("D"),
                        ["updatedAt"] = serialized,
                    },
                    limit: 10,
                    scopeFilter: null);
                echoedByVar.Documents.Should().BeEmpty();
                echoedByVar.CheckpointUpdatedAtRaw.Should().Be(serialized);

                // 3. Echo CLR DateTimeOffset via GraphQL variables (ParseValue path) and inline literal (ParseLiteral path).
                var echoedByClrVar = await PullPropertyDocsAsync(
                    executor,
                    new Dictionary<string, object?>(StringComparer.Ordinal)
                    {
                        ["lastDocumentId"] = doc.Id.ToString("D"),
                        ["updatedAt"] = dto,
                    },
                    limit: 10,
                    scopeFilter: null);
                echoedByClrVar.Documents.Should().BeEmpty();
                echoedByClrVar.CheckpointUpdatedAtRaw.Should().Be(serialized);

                var literalQuery = $$"""
                    query {
                      pullPropertyDoc(
                        checkpoint: { lastDocumentId: "{{doc.Id:D}}", updatedAt: "{{serialized}}" }
                        limit: 10
                      ) {
                        documents { id }
                        checkpoint { lastDocumentId updatedAt }
                      }
                    }
                    """;
                var literalResult = await executor.ExecuteAsync(literalQuery);
                using var literalJson = JsonDocument.Parse(literalResult.ToJson());
                literalJson.RootElement.TryGetProperty("errors", out _).Should().BeFalse(literalJson.RootElement.GetRawText());
                var literalPull = literalJson.RootElement.GetProperty("data").GetProperty("pullPropertyDoc");
                literalPull.GetProperty("documents").GetArrayLength().Should().Be(0);
                literalPull.GetProperty("checkpoint").GetProperty("updatedAt").GetString().Should().Be(serialized);
            },
            seed: "000000000101",
            iter: 150,
            threads: 1);

        // Reachability witnesses (anti-vacuity).
        sawSubMillisecondTicks.Should().BeGreaterThan(0);
        sawUtcOffset.Should().BeGreaterThan(0);
        sawNonUtcOffset.Should().BeGreaterThan(0);
        sawLeapDay.Should().BeGreaterThan(0);
    }

    [Fact]
    public async Task CheckpointDateTimeType_MalformedInputs_ShouldFailClosedViaGraphQL()
    {
        var store = new MutablePropertyDocStore();
        var services = new ServiceCollection();
        services.AddSingleton(store);
        services.AddSingleton<IDocumentService<PropertyDoc>>(new PropertyDocService(store));
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<PropertyDoc>()
            .AddInMemorySubscriptions();

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();

        // Malformed inputs must fail closed on both GraphQL variable coercion and inline literal parsing.
        var malformedGen = Gen.OneOf(
            Gen.Const(""),
            Gen.Const("   "),
            Gen.Const("not-a-timestamp"),
            Gen.Const("2026-13-01T00:00:00.0000000Z"),
            Gen.Const("2026-02-29T00:00:00.0000000Z"),
            Gen.Const("2026-04-01T25:00:00.0000000Z"),
            Gen.Const("2026-04-32T00:00:00.0000000Z"),
            Gen.Const("2026-04-01T12:60:00.0000000Z"),
            Gen.Const("2026-04-01T12:00:61.0000000Z"),
            Gen.Const("2026-04-01T12:00:00+25:00"),
            Gen.Const("2026-00-01T00:00:00.0000000Z"),
            Gen.Const("2026-04-01T12:00:00.abcZ"),
            Gen.String[Gen.Char.AlphaNumeric, 1, 20].Select(s => $"bad-{s}"));

        const string variableQuery = """
            query PullPropertyDocs($checkpoint: PropertyDocInputCheckpoint, $limit: Int!) {
              pullPropertyDoc(checkpoint: $checkpoint, limit: $limit) {
                documents { id }
                checkpoint { lastDocumentId updatedAt }
              }
            }
            """;

        var malformedChecked = 0;
        await malformedGen.SampleAsync(
            async malformed =>
            {
                malformedChecked++;
                var varRequest = QueryRequestBuilder.New()
                    .SetQuery(variableQuery)
                    .SetVariableValues(new Dictionary<string, object?>(StringComparer.Ordinal)
                    {
                        ["checkpoint"] = new Dictionary<string, object?>(StringComparer.Ordinal)
                        {
                            ["lastDocumentId"] = Guid.NewGuid().ToString("D"),
                            ["updatedAt"] = malformed,
                        },
                        ["limit"] = 10,
                    })
                    .Create();

                var varResult = await executor.ExecuteAsync(varRequest);
                using (var varJson = JsonDocument.Parse(varResult.ToJson()))
                {
                    varJson.RootElement.TryGetProperty("errors", out var varErrors).Should()
                        .BeTrue($"variable '{malformed}' must be rejected with a GraphQL error");
                    varErrors.GetArrayLength().Should().BeGreaterThan(0);
                }

                var escapedLiteral = JsonSerializer.Serialize(malformed);
                var literalQuery = $$"""
                    query {
                      pullPropertyDoc(
                        checkpoint: { lastDocumentId: "{{Guid.NewGuid():D}}", updatedAt: {{escapedLiteral}} }
                        limit: 10
                      ) {
                        documents { id }
                      }
                    }
                    """;

                var literalResult = await executor.ExecuteAsync(literalQuery);
                using var literalJson = JsonDocument.Parse(literalResult.ToJson());
                literalJson.RootElement.TryGetProperty("errors", out var literalErrors).Should()
                    .BeTrue($"literal '{malformed}' must be rejected with a GraphQL error");
                literalErrors.GetArrayLength().Should().BeGreaterThan(0);
            },
            seed: "000000000103",
            iter: 100,
            threads: 1);

        malformedChecked.Should().Be(100);
    }

    [Fact]
    public async Task QueryResolver_TieTolerantCheckpointPagination_ShouldTerminateDeliverExactOnceAndPreserveOrder()
    {
        // Arrange: reusable in-process GraphQL executor wired with real QueryResolver & CheckpointDateTimeType.
        var store = new MutablePropertyDocStore();
        var services = new ServiceCollection();
        services.AddSingleton(store);
        services.AddSingleton<IDocumentService<PropertyDoc>>(new PropertyDocService(store));
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<PropertyDoc>()
            .AddInMemorySubscriptions();

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();

        var baseTime = new DateTimeOffset(2026, 4, 16, 12, 0, 0, TimeSpan.Zero);

        // Small timestamp pool with dense exact ties AND distinct sub-millisecond offsets in the same ms.
        var timestampPool = new[]
        {
            baseTime,
            baseTime.AddTicks(1),
            baseTime.AddTicks(45),
            baseTime.AddTicks(3_000),
            baseTime.AddMilliseconds(1),
            baseTime.AddMilliseconds(1).AddTicks(7),
        };

        var docSpecGen = Gen.Guid.Select(
            Gen.Int[0, timestampPool.Length - 1],
            Gen.Bool,
            Gen.OneOf(Gen.Const("scope-a"), Gen.Const("scope-b")),
            (id, tsIndex, isDeleted, scope) => new PropertyDoc
            {
                Id = id,
                Title = $"doc-{id:N}",
                Scope = scope,
                UpdatedAt = timestampPool[tsIndex],
                IsDeleted = isDeleted,
                Topics = [scope],
            });

        var scenarioGen = Gen.OneOf(
                Gen.Const(Array.Empty<PropertyDoc>()),
                docSpecGen.Array[1, 30])
            .Select(
                Gen.Int[1, 8],
                Gen.OneOf(Gen.Const<string?>(() => null), Gen.Const<string?>("scope-a"), Gen.Const<string?>("scope-b")),
                static (docs, limit, scopeFilter) => (Docs: docs.DistinctBy(d => d.Id).ToArray(), Limit: limit, ScopeFilter: scopeFilter));

        var sawEmptyDataset = 0;
        var sawInteriorTieBoundary = 0;
        var sawSubMillisecondCluster = 0;
        var sawFilteredExclusion = 0;

        await scenarioGen.SampleAsync(
            async scenario =>
            {
                store.Reset(scenario.Docs);

                // Independent specification oracle: filter, then sort ascending by (UpdatedAt, Id.ToString() ordinal).
                var expected = scenario.Docs
                    .Where(d => scenario.ScopeFilter == null || string.Equals(d.Scope, scenario.ScopeFilter, StringComparison.Ordinal))
                    .OrderBy(d => d.UpdatedAt)
                    .ThenBy(d => d.Id.ToString("D"), StringComparer.Ordinal)
                    .ToList();

                if (scenario.Docs.Length == 0)
                {
                    sawEmptyDataset++;
                }

                if (scenario.ScopeFilter != null && expected.Count < scenario.Docs.Length)
                {
                    sawFilteredExclusion++;
                }

                // Check for distinct sub-ms timestamps within the same millisecond in expected sequence.
                for (var i = 1; i < expected.Count; i++)
                {
                    var prev = expected[i - 1].UpdatedAt;
                    var curr = expected[i].UpdatedAt;
                    if (prev != curr && prev.Ticks / TimeSpan.TicksPerMillisecond == curr.Ticks / TimeSpan.TicksPerMillisecond)
                    {
                        sawSubMillisecondCluster++;
                        break;
                    }
                }

                var maxIterations = (expected.Count / scenario.Limit) + 3;
                var delivered = new List<(Guid Id, DateTimeOffset UpdatedAt)>();
                var seenIds = new HashSet<Guid>();
                var pageLastTimestamps = new List<(DateTimeOffset FirstTs, DateTimeOffset LastTs)>();

                Dictionary<string, object?>? checkpoint = null;
                string? prevCheckpointUpdatedAtRaw = null;
                Guid? prevCheckpointLastId = null;
                DateTimeOffset? prevCheckpointTs = null;
                var terminated = false;

                for (var iter = 0; iter < maxIterations; iter++)
                {
                    var page = await PullPropertyDocsAsync(executor, checkpoint, scenario.Limit, scenario.ScopeFilter);

                    if (page.Documents.Count == 0)
                    {
                        terminated = true;

                        // Empty page must echo the previous checkpoint unchanged (or null/null when empty from start).
                        page.CheckpointLastId.Should().Be(prevCheckpointLastId);
                        page.CheckpointUpdatedAtRaw.Should().Be(prevCheckpointUpdatedAtRaw);
                        break;
                    }

                    page.Documents.Count.Should().BeInRange(1, scenario.Limit);
                    page.CheckpointLastId.Should().Be(page.Documents[^1].Id);
                    page.CheckpointUpdatedAtRaw.Should().NotBeNull();
                    var currentCpTs = DateTimeOffset.Parse(page.CheckpointUpdatedAtRaw!, CultureInfo.InvariantCulture);

                    // Match the stored full-precision timestamp of the last document on the page.
                    var lastDocInStore = store.GetById(page.Documents[^1].Id)!;
                    currentCpTs.Should().Be(lastDocInStore.UpdatedAt);

                    if (prevCheckpointTs.HasValue && prevCheckpointLastId.HasValue)
                    {
                        CompareOrderKey(currentCpTs, page.CheckpointLastId!.Value, prevCheckpointTs.Value, prevCheckpointLastId.Value)
                            .Should().BeGreaterThan(0, "checkpoints must strictly advance across pages");
                    }

                    var firstDocInStore = store.GetById(page.Documents[0].Id)!;
                    if (pageLastTimestamps.Count > 0 && pageLastTimestamps[^1].LastTs == firstDocInStore.UpdatedAt)
                    {
                        sawInteriorTieBoundary++;
                    }

                    pageLastTimestamps.Add((firstDocInStore.UpdatedAt, lastDocInStore.UpdatedAt));

                    foreach (var doc in page.Documents)
                    {
                        seenIds.Add(doc.Id).Should().BeTrue($"document {doc.Id} must not be duplicated across pages");
                        if (scenario.ScopeFilter != null)
                        {
                            doc.Scope.Should().Be(scenario.ScopeFilter);
                        }

                        var storedDoc = store.GetById(doc.Id)!;
                        delivered.Add((doc.Id, storedDoc.UpdatedAt));
                    }

                    prevCheckpointUpdatedAtRaw = page.CheckpointUpdatedAtRaw;
                    prevCheckpointLastId = page.CheckpointLastId;
                    prevCheckpointTs = currentCpTs;
                    checkpoint = new Dictionary<string, object?>(StringComparer.Ordinal)
                    {
                        ["lastDocumentId"] = page.CheckpointLastId!.Value.ToString("D"),
                        ["updatedAt"] = page.CheckpointUpdatedAtRaw,
                    };
                }

                terminated.Should().BeTrue("pagination must terminate within bounded iterations");
                delivered.Select(d => d.Id).Should().Equal(expected.Select(d => d.Id));
            },
            seed: "000000000104",
            iter: 80,
            threads: 1);

        // Reachability witnesses (anti-vacuity).
        sawEmptyDataset.Should().BeGreaterThan(0);
        sawInteriorTieBoundary.Should().BeGreaterThan(0);
        sawSubMillisecondCluster.Should().BeGreaterThan(0);
        sawFilteredExclusion.Should().BeGreaterThan(0);
    }

    [Fact]
    public async Task MutationResolver_BatchCategorizationAndUpfrontAuthorization_ShouldEnforceSecurityAndAtomicityUniversally()
    {
        // Arrange: build two reusable executors:
        // 1) SecuredDoc with stacked policies on Read (2), Create (2), Update (2), Delete (2).
        // 2) WriteOnlySecuredDoc with NO Read policy, and stacked policies on Create (2), Update (2), Delete (2).
        var securedStore = new MutablePropertyDocStore();
        var writeOnlyStore = new MutablePropertyDocStore();

        var securedExecutor = await BuildMutationExecutorAsync(securedStore, requireReadPolicies: true);
        var writeOnlyExecutor = await BuildMutationExecutorAsync(writeOnlyStore, requireReadPolicies: false);

        var initialDocGen = Gen.Guid.Select(
            Gen.Bool,
            Gen.Int[0, 5000],
            static (id, isDeleted, offsetMs) => new PropertyDoc
            {
                Id = id,
                Title = $"secret-{id:N}",
                Scope = "scope-a",
                UpdatedAt = new DateTimeOffset(2026, 4, 16, 12, 0, 0, TimeSpan.Zero).AddMilliseconds(offsetMs),
                IsDeleted = isDeleted,
                Topics = ["scope-a"],
            });

        var cleanWriteRowKindGen = Gen.OneOf(
            Gen.Const(RowKind.CleanCreate),
            Gen.Const(RowKind.CleanUpdate),
            Gen.Const(RowKind.CleanDelete));

        var rowKindGen = Gen.OneOf(
            Gen.Const(RowKind.NullRow),
            Gen.Const(RowKind.CleanCreate),
            Gen.Const(RowKind.ConflictCreateOnExisting),
            Gen.Const(RowKind.CleanUpdate),
            Gen.Const(RowKind.CleanDelete),
            Gen.Const(RowKind.StaleMasterConflict),
            Gen.Const(RowKind.NonExistentMasterConflict));

        // Mix full-permission masks, mixed-operation partial masks, first-policy-only masks (testing stacked 2nd policy),
        // and uniform random 8-bit masks so every security and commit regime is richly exercised.
        var permissionMaskGen = Gen.OneOf(
            Gen.Const(0b1111_1111), // all 8 policies granted
            Gen.Const(0b0011_1111), // Read + Create + Update granted, Delete denied
            Gen.Const(0b1100_1111), // Read + Create + Delete granted, Update denied
            Gen.Const(0b0101_0101), // first policy of each stacked pair granted, second denied
            Gen.Int[0, 255]);

        var batchGen = Gen.Bool.Select(
            initialDocGen.Array[1, 5],
            Gen.OneOf(Gen.Const(true), Gen.Const(true), Gen.Const(false)), // isAuthenticated (~67% auth, ~33% unauth)
            permissionMaskGen,
            Gen.OneOf(
                Gen.Const<RowKind[]?>(() => null),
                Gen.Const<RowKind[]?>([]),
                Gen.Const<RowKind[]?>([RowKind.NullRow]),
                cleanWriteRowKindGen.Array[1, 4].Select(arr => (RowKind[]?)arr),
                rowKindGen.Array[1, 5].Select(arr => (RowKind[]?)arr)),
            static (enforceRead, initialDocs, isAuth, permMask, rows) => new MutationScenario(
                enforceRead,
                initialDocs.DistinctBy(d => d.Id).ToArray(),
                isAuth,
                permMask,
                rows));

        var sawReadAuthDenied = 0;
        var sawUnauthenticatedDenied = 0;
        var sawStackedSecondPolicyDenied = 0;
        var sawMixedBatchWriteDenied = 0;
        var sawConflictWholeBatchAbort = 0;
        var sawCleanAuthorizedCommit = 0;
        var sawNullOrEmptyBatch = 0;
        var sawAllNullRowBatch = 0;
        var unauthenticatedVariant = 0;

        await batchGen.SampleAsync(
            async scenario =>
            {
                var store = scenario.EnforceReadPolicies ? securedStore : writeOnlyStore;
                var executor = scenario.EnforceReadPolicies ? securedExecutor : writeOnlyExecutor;
                store.Reset(scenario.InitialDocs);

                var snapshotBefore = scenario.InitialDocs.ToDictionary(
                    d => d.Id,
                    d => new ExpectedDocState(d.Id, d.Title, d.Scope, d.IsDeleted, d.UpdatedAt));

                var pushRows = BuildPushRows(scenario.Rows, scenario.InitialDocs, snapshotBefore, out var oracle);

                var hasReadA = (scenario.PermissionMask & (1 << 0)) != 0;
                var hasReadB = (scenario.PermissionMask & (1 << 1)) != 0;
                var hasCreateA = (scenario.PermissionMask & (1 << 2)) != 0;
                var hasCreateB = (scenario.PermissionMask & (1 << 3)) != 0;
                var hasUpdateA = (scenario.PermissionMask & (1 << 4)) != 0;
                var hasUpdateB = (scenario.PermissionMask & (1 << 5)) != 0;
                var hasDeleteA = (scenario.PermissionMask & (1 << 6)) != 0;
                var hasDeleteB = (scenario.PermissionMask & (1 << 7)) != 0;

                var principal = BuildPrincipal(
                    scenario.IsAuthenticated,
                    ref unauthenticatedVariant,
                    hasReadA, hasReadB, hasCreateA, hasCreateB, hasUpdateA, hasUpdateB, hasDeleteA, hasDeleteB);

                // Act: execute pushPropertyDoc through the real HotChocolate MutationResolver pipeline.
                var beforePushUtc = DateTimeOffset.UtcNow;
                var (rawJson, json) = await ExecutePushPropertyDocAsync(executor, pushRows, principal);
                var afterPushUtc = DateTimeOffset.UtcNow;
                using var jsonDoc = json;

                jsonDoc.RootElement.TryGetProperty("errors", out _).Should().BeFalse(rawJson);
                var payload = jsonDoc.RootElement.GetProperty("data").GetProperty("pushPropertyDoc");
                var conflictsEl = payload.GetProperty("propertyDoc");
                var errorsEl = payload.GetProperty("errors");

                // RxDB protocol invariant: push payload document list is ALWAYS a non-null array.
                conflictsEl.ValueKind.Should().Be(JsonValueKind.Array);

                // 1. NoUnauthorizedDisclosure: Operation.Read fails closed before GetDocumentByIdAsync or early return.
                if (scenario.EnforceReadPolicies && (!scenario.IsAuthenticated || !hasReadA || !hasReadB))
                {
                    if (!scenario.IsAuthenticated)
                    {
                        sawUnauthenticatedDenied++;
                        AssertMappedError(conflictsEl, errorsEl, "AuthenticationError");
                    }
                    else
                    {
                        sawReadAuthDenied++;
                        if (hasReadA && !hasReadB)
                        {
                            sawStackedSecondPolicyDenied++;
                        }

                        AssertMappedError(conflictsEl, errorsEl, "UnauthorizedAccessError");
                    }

                    store.GetDocumentByIdCalls.Should().Be(0, "Operation.Read denial must prevent any storage reads");
                    store.TotalMutatingCalls.Should().Be(0);
                    foreach (var initial in scenario.InitialDocs)
                    {
                        rawJson.Should().NotContain(initial.Title, "stored document fields must never leak");
                    }

                    AssertStoreMatches(store, snapshotBefore, beforePushUtc, afterPushUtc);
                    return;
                }

                // 2. Null, empty, or all-null rows -> no conflicts, no writes.
                if (oracle.NonNullRowCount == 0)
                {
                    sawNullOrEmptyBatch++;
                    if (pushRows is { Count: > 0 })
                    {
                        sawAllNullRowBatch++;
                    }

                    errorsEl.ValueKind.Should().Be(JsonValueKind.Null);
                    conflictsEl.GetArrayLength().Should().Be(0);
                    store.GetDocumentByIdCalls.Should().Be(0);
                    store.TotalMutatingCalls.Should().Be(0);
                    AssertStoreMatches(store, snapshotBefore, beforePushUtc, afterPushUtc);
                    return;
                }

                // 3. Single-conflict whole-batch abort: any conflict returns conflicts and executes ZERO writes.
                if (oracle.ExpectedConflicts.Count > 0)
                {
                    if (oracle.RequiresCreate || oracle.RequiresUpdate || oracle.RequiresDelete)
                    {
                        sawConflictWholeBatchAbort++;
                    }

                    errorsEl.ValueKind.Should().Be(JsonValueKind.Null);
                    var actualConflicts = conflictsEl.EnumerateArray()
                        .Select(c => new ExpectedConflict(
                            c.GetProperty("id").GetGuid(),
                            c.GetProperty("title").GetString()!,
                            c.GetProperty("isDeleted").GetBoolean()))
                        .ToList();
                    actualConflicts.Should().Equal(oracle.ExpectedConflicts);
                    store.TotalMutatingCalls.Should().Be(0, "any conflict must abort all writes in the batch");
                    AssertStoreMatches(store, snapshotBefore, beforePushUtc, afterPushUtc);
                    return;
                }

                // 4. Upfront batch write authorization (NoPartialBatchWrite):
                var createAllowed = scenario.IsAuthenticated && hasCreateA && hasCreateB;
                var updateAllowed = scenario.IsAuthenticated && hasUpdateA && hasUpdateB;
                var deleteAllowed = scenario.IsAuthenticated && hasDeleteA && hasDeleteB;

                var writeDenied = (oracle.RequiresCreate && !createAllowed)
                                  || (oracle.RequiresUpdate && !updateAllowed)
                                  || (oracle.RequiresDelete && !deleteAllowed);

                if (writeDenied)
                {
                    var expectedError = scenario.IsAuthenticated ? "UnauthorizedAccessError" : "AuthenticationError";
                    if (!scenario.IsAuthenticated)
                    {
                        sawUnauthenticatedDenied++;
                    }
                    else
                    {
                        var anyAllowedOp = (oracle.RequiresCreate && createAllowed)
                                           || (oracle.RequiresUpdate && updateAllowed)
                                           || (oracle.RequiresDelete && deleteAllowed);
                        if (anyAllowedOp)
                        {
                            sawMixedBatchWriteDenied++;
                        }

                        if ((oracle.RequiresCreate && hasCreateA && !hasCreateB)
                            || (oracle.RequiresUpdate && hasUpdateA && !hasUpdateB)
                            || (oracle.RequiresDelete && hasDeleteA && !hasDeleteB))
                        {
                            sawStackedSecondPolicyDenied++;
                        }
                    }

                    AssertMappedError(conflictsEl, errorsEl, expectedError);
                    store.TotalMutatingCalls.Should().Be(0, "NoPartialBatchWrite: unauthorized write must execute zero service mutations");
                    AssertStoreMatches(store, snapshotBefore, beforePushUtc, afterPushUtc);
                    return;
                }

                // 5. All checks passed, zero conflicts -> atomic commit.
                sawCleanAuthorizedCommit++;
                errorsEl.ValueKind.Should().Be(JsonValueKind.Null);
                conflictsEl.GetArrayLength().Should().Be(0);
                store.CreateCalls.Should().Be(oracle.ExpectedCreates);
                store.UpdateCalls.Should().Be(oracle.ExpectedUpdates);
                store.DeleteCalls.Should().Be(oracle.ExpectedDeletes);
                store.SaveChangesCalls.Should().Be(1);
                AssertStoreMatches(store, oracle.ExpectedPostCommitStore, beforePushUtc, afterPushUtc);
            },
            seed: "000000000105",
            iter: 250,
            threads: 1);

        // Reachability witnesses (anti-vacuity).
        sawReadAuthDenied.Should().BeGreaterThan(0);
        sawUnauthenticatedDenied.Should().BeGreaterThan(0);
        sawStackedSecondPolicyDenied.Should().BeGreaterThan(0);
        sawMixedBatchWriteDenied.Should().BeGreaterThan(0);
        sawConflictWholeBatchAbort.Should().BeGreaterThan(0);
        sawCleanAuthorizedCommit.Should().BeGreaterThan(0);
        sawNullOrEmptyBatch.Should().BeGreaterThan(0);
        sawAllNullRowBatch.Should().BeGreaterThan(0);
    }

    private static async Task<IRequestExecutor> BuildMutationExecutorAsync(
        MutablePropertyDocStore store,
        bool requireReadPolicies)
    {
        var services = new ServiceCollection();
        services.AddSingleton(store);
        services.AddSingleton<IDocumentService<PropertyDoc>>(new PropertyDocService(store));
        services.AddSingleton<IAuthorizationService, ClaimBasedAuthorizationService>();
        services.AddGraphQLServer()
            .AddAuthorization()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<PropertyDoc>(options =>
            {
                if (requireReadPolicies)
                {
                    options.Security
                        .RequirePolicyToRead(PolicyReadA)
                        .RequirePolicyToRead(PolicyReadB);
                }

                options.Security
                    .RequirePolicyToCreate(PolicyCreateA)
                    .RequirePolicyToCreate(PolicyCreateB)
                    .RequirePolicyToUpdate(PolicyUpdateA)
                    .RequirePolicyToUpdate(PolicyUpdateB)
                    .RequirePolicyToDelete(PolicyDeleteA)
                    .RequirePolicyToDelete(PolicyDeleteB);
            })
            .AddInMemorySubscriptions();

        return await services.BuildServiceProvider().GetRequestExecutorAsync();
    }

    private static async Task<PullPageResult> PullPropertyDocsAsync(
        IRequestExecutor executor,
        Dictionary<string, object?>? checkpoint,
        int limit,
        string? scopeFilter)
    {
        const string query = """
            query PullPropertyDocs($checkpoint: PropertyDocInputCheckpoint, $limit: Int!, $where: PropertyDocFilterInput) {
              pullPropertyDoc(checkpoint: $checkpoint, limit: $limit, where: $where) {
                documents {
                  id
                  scope
                }
                checkpoint {
                  lastDocumentId
                  updatedAt
                }
              }
            }
            """;

        Dictionary<string, object?>? where = scopeFilter == null
            ? null
            : new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["scope"] = new Dictionary<string, object?>(StringComparer.Ordinal)
                {
                    ["eq"] = scopeFilter,
                },
            };

        var request = QueryRequestBuilder.New()
            .SetQuery(query)
            .SetVariableValues(new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["checkpoint"] = checkpoint,
                ["limit"] = limit,
                ["where"] = where,
            })
            .Create();

        var result = await executor.ExecuteAsync(request);
        using var json = JsonDocument.Parse(result.ToJson());
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());

        var pull = json.RootElement.GetProperty("data").GetProperty("pullPropertyDoc");
        var docs = pull.GetProperty("documents")
            .EnumerateArray()
            .Select(d => (d.GetProperty("id").GetGuid(), d.GetProperty("scope").GetString()!))
            .ToList();

        var cp = pull.GetProperty("checkpoint");
        var lastIdStr = cp.GetProperty("lastDocumentId").GetString();
        var updatedAtStr = cp.GetProperty("updatedAt").GetString();

        return new PullPageResult(
            docs,
            string.IsNullOrEmpty(lastIdStr) ? null : Guid.Parse(lastIdStr),
            updatedAtStr);
    }

    private static async Task<(string RawJson, JsonDocument Json)> ExecutePushPropertyDocAsync(
        IRequestExecutor executor,
        List<object?>? pushRows,
        ClaimsPrincipal? principal)
    {
        const string mutation = """
            mutation PushPropertyDoc($input: PushPropertyDocInput!) {
              pushPropertyDoc(input: $input) {
                propertyDoc {
                  id
                  title
                  isDeleted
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

        var builder = QueryRequestBuilder.New()
            .SetQuery(mutation)
            .SetVariableValues(new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["input"] = new Dictionary<string, object?>(StringComparer.Ordinal)
                {
                    ["propertyDocPushRow"] = pushRows,
                },
            });

        if (principal != null)
        {
            builder.AddGlobalState(nameof(ClaimsPrincipal), principal);
        }

        var result = await executor.ExecuteAsync(builder.Create());
        var rawJson = result.ToJson();
        return (rawJson, JsonDocument.Parse(rawJson));
    }

    private static List<object?>? BuildPushRows(
        RowKind[]? rowKinds,
        PropertyDoc[] initialDocs,
        Dictionary<Guid, ExpectedDocState> snapshotBefore,
        out BatchOracle oracle)
    {
        var nonNullRows = 0;
        var creates = 0;
        var updates = 0;
        var deletes = 0;
        var expectedConflicts = new List<ExpectedConflict>();
        var expectedPostCommitStore = new Dictionary<Guid, ExpectedDocState>(snapshotBefore);

        if (rowKinds == null)
        {
            oracle = new BatchOracle(0, 0, 0, 0, expectedConflicts, expectedPostCommitStore);
            return null;
        }

        var availableExisting = new Queue<PropertyDoc>(initialDocs);
        var usedIds = new HashSet<Guid>(initialDocs.Select(d => d.Id));
        var idCounter = 0;
        var rows = new List<object?>(rowKinds.Length);

        for (var rowIndex = 0; rowIndex < rowKinds.Length; rowIndex++)
        {
            switch (rowKinds[rowIndex])
            {
                case RowKind.NullRow:
                    rows.Add(null);
                    break;

                case RowKind.CleanCreate:
                    nonNullRows++;
                    creates++;
                    AddCleanCreateRow(rows, expectedPostCommitStore, usedIds, ref idCounter, rowIndex);
                    break;

                case RowKind.ConflictCreateOnExisting:
                    if (availableExisting.TryDequeue(out var existingForCreateConflict))
                    {
                        nonNullRows++;
                        expectedConflicts.Add(new ExpectedConflict(
                            existingForCreateConflict.Id,
                            existingForCreateConflict.Title,
                            existingForCreateConflict.IsDeleted));
                        rows.Add(MakeRow(null, existingForCreateConflict.Id, "probe-title", new DateTimeOffset(2026, 4, 16, 12, 1, 0, TimeSpan.Zero), false));
                    }
                    else
                    {
                        nonNullRows++;
                        creates++;
                        AddCleanCreateRow(rows, expectedPostCommitStore, usedIds, ref idCounter, rowIndex);
                    }

                    break;

                case RowKind.CleanUpdate:
                    if (availableExisting.TryDequeue(out var existingForUpdate))
                    {
                        nonNullRows++;
                        updates++;
                        var updatedTitle = $"updated-{rowIndex}-{existingForUpdate.Id:N}";
                        expectedPostCommitStore[existingForUpdate.Id] = new ExpectedDocState(
                            existingForUpdate.Id,
                            updatedTitle,
                            "scope-a",
                            false,
                            ExactUpdatedAt: null);
                        rows.Add(MakeRow(existingForUpdate, existingForUpdate.Id, updatedTitle, existingForUpdate.UpdatedAt, false));
                    }
                    else
                    {
                        nonNullRows++;
                        creates++;
                        AddCleanCreateRow(rows, expectedPostCommitStore, usedIds, ref idCounter, rowIndex);
                    }

                    break;

                case RowKind.CleanDelete:
                    if (availableExisting.TryDequeue(out var existingForDelete))
                    {
                        nonNullRows++;
                        deletes++;
                        expectedPostCommitStore[existingForDelete.Id] = new ExpectedDocState(
                            existingForDelete.Id,
                            existingForDelete.Title,
                            "scope-a",
                            true,
                            ExactUpdatedAt: null);
                        rows.Add(MakeRow(existingForDelete, existingForDelete.Id, existingForDelete.Title, existingForDelete.UpdatedAt, true));
                    }
                    else
                    {
                        nonNullRows++;
                        creates++;
                        AddCleanCreateRow(rows, expectedPostCommitStore, usedIds, ref idCounter, rowIndex);
                    }

                    break;

                case RowKind.StaleMasterConflict:
                    if (availableExisting.TryDequeue(out var existingForStale))
                    {
                        nonNullRows++;
                        expectedConflicts.Add(new ExpectedConflict(
                            existingForStale.Id,
                            existingForStale.Title,
                            existingForStale.IsDeleted));
                        var staleMaster = new PropertyDoc
                        {
                            Id = existingForStale.Id,
                            Title = "stale-master-title",
                            Scope = existingForStale.Scope,
                            UpdatedAt = existingForStale.UpdatedAt.AddMinutes(-5),
                            IsDeleted = !existingForStale.IsDeleted,
                            Topics = existingForStale.Topics,
                        };
                        rows.Add(MakeRow(staleMaster, existingForStale.Id, "client-edit", existingForStale.UpdatedAt, false));
                    }
                    else
                    {
                        nonNullRows++;
                        var ghostId = NextDeterministicId(ref idCounter, usedIds);
                        var ghostMaster = new PropertyDoc
                        {
                            Id = ghostId,
                            Title = "ghost",
                            Scope = "scope-a",
                            UpdatedAt = new DateTimeOffset(2026, 4, 16, 11, 0, 0, TimeSpan.Zero),
                            IsDeleted = false,
                            Topics = ["scope-a"],
                        };
                        expectedConflicts.Add(new ExpectedConflict(ghostMaster.Id, ghostMaster.Title, ghostMaster.IsDeleted));
                        rows.Add(MakeRow(ghostMaster, ghostId, "client-edit", ghostMaster.UpdatedAt, false));
                    }

                    break;

                case RowKind.NonExistentMasterConflict:
                    nonNullRows++;
                    var missingId = NextDeterministicId(ref idCounter, usedIds);
                    var missingMaster = new PropertyDoc
                    {
                        Id = missingId,
                        Title = "missing-master",
                        Scope = "scope-a",
                        UpdatedAt = new DateTimeOffset(2026, 4, 16, 11, 0, 0, TimeSpan.Zero),
                        IsDeleted = false,
                        Topics = ["scope-a"],
                    };
                    expectedConflicts.Add(new ExpectedConflict(missingMaster.Id, missingMaster.Title, missingMaster.IsDeleted));
                    rows.Add(MakeRow(missingMaster, missingId, "client-new", missingMaster.UpdatedAt, false));
                    break;
            }
        }

        oracle = new BatchOracle(nonNullRows, creates, updates, deletes, expectedConflicts, expectedPostCommitStore);
        return rows;
    }

    private static void AddCleanCreateRow(
        List<object?> rows,
        Dictionary<Guid, ExpectedDocState> expectedPostCommitStore,
        HashSet<Guid> usedIds,
        ref int idCounter,
        int rowIndex)
    {
        var createdId = NextDeterministicId(ref idCounter, usedIds);
        var createdTitle = $"created-{rowIndex}-{createdId:N}";
        expectedPostCommitStore[createdId] = new ExpectedDocState(
            createdId,
            createdTitle,
            "scope-a",
            false,
            ExactUpdatedAt: null);
        rows.Add(MakeRow(null, createdId, createdTitle, new DateTimeOffset(2026, 4, 16, 12, 1, 0, TimeSpan.Zero), false));
    }

    private static Guid NextDeterministicId(ref int counter, HashSet<Guid> usedIds)
    {
        Span<byte> bytes = stackalloc byte[16];
        bytes[0] = 0x10;
        bytes[1] = 0x50;

        while (true)
        {
            counter++;
            BinaryPrimitives.WriteInt32BigEndian(bytes[12..], counter);
            var candidate = new Guid(bytes);
            if (usedIds.Add(candidate))
            {
                return candidate;
            }
        }
    }

    private static Dictionary<string, object?> MakeRow(
        PropertyDoc? assumedMaster,
        Guid newId,
        string newTitle,
        DateTimeOffset newUpdatedAt,
        bool newIsDeleted)
    {
        return new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["assumedMasterState"] = assumedMaster == null
                ? null
                : new Dictionary<string, object?>(StringComparer.Ordinal)
                {
                    ["id"] = assumedMaster.Id,
                    ["title"] = assumedMaster.Title,
                    ["scope"] = assumedMaster.Scope,
                    ["updatedAt"] = assumedMaster.UpdatedAt.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ", CultureInfo.InvariantCulture),
                    ["isDeleted"] = assumedMaster.IsDeleted,
                    ["topics"] = assumedMaster.Topics ?? [],
                },
            ["newDocumentState"] = new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["id"] = newId,
                ["title"] = newTitle,
                ["scope"] = "scope-a",
                ["updatedAt"] = newUpdatedAt.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ", CultureInfo.InvariantCulture),
                ["isDeleted"] = newIsDeleted,
                ["topics"] = new[] { "scope-a" },
            },
        };
    }

    private static ClaimsPrincipal? BuildPrincipal(
        bool isAuthenticated,
        ref int unauthenticatedVariant,
        bool readA,
        bool readB,
        bool createA,
        bool createB,
        bool updateA,
        bool updateB,
        bool deleteA,
        bool deleteB)
    {
        if (!isAuthenticated)
        {
            return (unauthenticatedVariant++ % 3) switch
            {
                0 => null,
                1 => new ClaimsPrincipal(),
                _ => new ClaimsPrincipal(new ClaimsIdentity()),
            };
        }

        var claims = new List<Claim> { new(ClaimTypes.NameIdentifier, "prop-user") };
        if (readA) claims.Add(new Claim("policy", PolicyReadA));
        if (readB) claims.Add(new Claim("policy", PolicyReadB));
        if (createA) claims.Add(new Claim("policy", PolicyCreateA));
        if (createB) claims.Add(new Claim("policy", PolicyCreateB));
        if (updateA) claims.Add(new Claim("policy", PolicyUpdateA));
        if (updateB) claims.Add(new Claim("policy", PolicyUpdateB));
        if (deleteA) claims.Add(new Claim("policy", PolicyDeleteA));
        if (deleteB) claims.Add(new Claim("policy", PolicyDeleteB));

        return new ClaimsPrincipal(new ClaimsIdentity(claims, authenticationType: "PropertyTest"));
    }

    private static void AssertMappedError(JsonElement conflictsEl, JsonElement errorsEl, string expectedTypename)
    {
        conflictsEl.ValueKind.Should().Be(JsonValueKind.Array);
        conflictsEl.GetArrayLength().Should().Be(0);
        errorsEl.ValueKind.Should().Be(JsonValueKind.Array);
        errorsEl.GetArrayLength().Should().Be(1);
        errorsEl[0].GetProperty("__typename").GetString().Should().Be(expectedTypename);
    }

    private static void AssertStoreMatches(
        MutablePropertyDocStore store,
        IReadOnlyDictionary<Guid, ExpectedDocState> expectedStore,
        DateTimeOffset beforePushUtc,
        DateTimeOffset afterPushUtc)
    {
        var current = store.Snapshot();
        current.Should().HaveCount(expectedStore.Count);
        foreach (var (id, expected) in expectedStore)
        {
            current.Should().ContainKey(id);
            var actual = current[id];
            actual.Id.Should().Be(expected.Id);
            actual.Title.Should().Be(expected.Title);
            actual.Scope.Should().Be(expected.Scope);
            actual.IsDeleted.Should().Be(expected.IsDeleted);
            if (expected.ExactUpdatedAt.HasValue)
            {
                actual.UpdatedAt.Should().Be(expected.ExactUpdatedAt.Value);
            }
            else
            {
                actual.UpdatedAt.Offset.Should().Be(TimeSpan.Zero);
                actual.UpdatedAt.Should().BeOnOrAfter(beforePushUtc).And.BeOnOrBefore(afterPushUtc);
            }
        }
    }

    private static int CompareOrderKey(DateTimeOffset leftTs, Guid leftId, DateTimeOffset rightTs, Guid rightId)
    {
        var tsCompare = leftTs.CompareTo(rightTs);
        return tsCompare != 0
            ? tsCompare
            : string.CompareOrdinal(leftId.ToString("D"), rightId.ToString("D"));
    }

    private enum RowKind
    {
        NullRow = 0,
        CleanCreate = 1,
        ConflictCreateOnExisting = 2,
        CleanUpdate = 3,
        CleanDelete = 4,
        StaleMasterConflict = 5,
        NonExistentMasterConflict = 6,
    }

    private sealed record ExpectedConflict(
        Guid Id,
        string Title,
        bool IsDeleted);

    private sealed record ExpectedDocState(
        Guid Id,
        string Title,
        string Scope,
        bool IsDeleted,
        DateTimeOffset? ExactUpdatedAt);

    private sealed record BatchOracle(
        int NonNullRowCount,
        int ExpectedCreates,
        int ExpectedUpdates,
        int ExpectedDeletes,
        IReadOnlyList<ExpectedConflict> ExpectedConflicts,
        IReadOnlyDictionary<Guid, ExpectedDocState> ExpectedPostCommitStore)
    {
        public bool RequiresCreate => ExpectedCreates > 0;

        public bool RequiresUpdate => ExpectedUpdates > 0;

        public bool RequiresDelete => ExpectedDeletes > 0;
    }

    private sealed record MutationScenario(
        bool EnforceReadPolicies,
        PropertyDoc[] InitialDocs,
        bool IsAuthenticated,
        int PermissionMask,
        RowKind[]? Rows);

    private sealed record PullPageResult(
        IReadOnlyList<(Guid Id, string Scope)> Documents,
        Guid? CheckpointLastId,
        string? CheckpointUpdatedAtRaw);

    [GraphQLName("PropertyDoc")]
    private sealed class PropertyDoc : IReplicatedDocument
    {
        public required Guid Id { get; init; }

        public required string Title { get; set; }

        public required string Scope { get; set; }

        public required DateTimeOffset UpdatedAt { get; set; }

        public required bool IsDeleted { get; set; }

        public List<string>? Topics { get; init; }
    }

    private sealed class MutablePropertyDocStore
    {
        private readonly Dictionary<Guid, PropertyDoc> _docs = [];

        public int GetDocumentByIdCalls { get; private set; }

        public int CreateCalls { get; private set; }

        public int UpdateCalls { get; private set; }

        public int DeleteCalls { get; private set; }

        public int SaveChangesCalls { get; private set; }

        public int TotalMutatingCalls => CreateCalls + UpdateCalls + DeleteCalls + SaveChangesCalls;

        public void Reset(IEnumerable<PropertyDoc> seed)
        {
            _docs.Clear();
            foreach (var doc in seed)
            {
                _docs[doc.Id] = new PropertyDoc
                {
                    Id = doc.Id,
                    Title = doc.Title,
                    Scope = doc.Scope,
                    UpdatedAt = doc.UpdatedAt,
                    IsDeleted = doc.IsDeleted,
                    Topics = doc.Topics?.ToList(),
                };
            }

            GetDocumentByIdCalls = 0;
            CreateCalls = 0;
            UpdateCalls = 0;
            DeleteCalls = 0;
            SaveChangesCalls = 0;
        }

        public IQueryable<PropertyDoc> Queryable() => _docs.Values.AsQueryable();

        public PropertyDoc? GetById(Guid id) => _docs.GetValueOrDefault(id);

        public PropertyDoc? ReadById(Guid id)
        {
            GetDocumentByIdCalls++;
            return _docs.GetValueOrDefault(id);
        }

        public void Create(PropertyDoc doc)
        {
            CreateCalls++;
            _docs[doc.Id] = doc;
        }

        public void Update(PropertyDoc doc)
        {
            UpdateCalls++;
            _docs[doc.Id] = doc;
        }

        public void MarkDeleted(PropertyDoc doc)
        {
            DeleteCalls++;
            doc.IsDeleted = true;
            _docs[doc.Id] = doc;
        }

        public void SaveChanges()
        {
            SaveChangesCalls++;
        }

        public Dictionary<Guid, PropertyDoc> Snapshot() => new(_docs);
    }

    private sealed class PropertyDocService(MutablePropertyDocStore store) : IDocumentService<PropertyDoc>
    {
        public IQueryable<PropertyDoc> GetQueryableDocuments() => store.Queryable();

        public Task<List<PropertyDoc>> ExecuteQueryAsync(IQueryable<PropertyDoc> query, CancellationToken cancellationToken) =>
            Task.FromResult(query.ToList());

        public Task<PropertyDoc?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken) =>
            Task.FromResult(store.ReadById(id));

        public Task<PropertyDoc> CreateDocumentAsync(PropertyDoc document, CancellationToken cancellationToken)
        {
            store.Create(document);
            return Task.FromResult(document);
        }

        public Task<PropertyDoc> UpdateDocumentAsync(PropertyDoc document, CancellationToken cancellationToken)
        {
            store.Update(document);
            return Task.FromResult(document);
        }

        public Task<PropertyDoc> MarkAsDeletedAsync(PropertyDoc document, CancellationToken cancellationToken)
        {
            store.MarkDeleted(document);
            return Task.FromResult(document);
        }

        public bool AreDocumentsEqual(PropertyDoc document1, PropertyDoc document2) =>
            document1.Id == document2.Id
            && string.Equals(document1.Title, document2.Title, StringComparison.Ordinal)
            && string.Equals(document1.Scope, document2.Scope, StringComparison.Ordinal)
            && document1.UpdatedAt == document2.UpdatedAt
            && document1.IsDeleted == document2.IsDeleted;

        public Task SaveChangesAsync(CancellationToken cancellationToken)
        {
            store.SaveChanges();
            return Task.CompletedTask;
        }
    }

    private sealed class ClaimBasedAuthorizationService : IAuthorizationService
    {
        public Task<AuthorizationResult> AuthorizeAsync(
            ClaimsPrincipal user,
            object? resource,
            IEnumerable<IAuthorizationRequirement> requirements) =>
            Task.FromResult(AuthorizationResult.Failed());

        public Task<AuthorizationResult> AuthorizeAsync(
            ClaimsPrincipal user,
            object? resource,
            string policyName)
        {
            var hasClaim = user.HasClaim(c =>
                string.Equals(c.Type, "policy", StringComparison.Ordinal)
                && string.Equals(c.Value, policyName, StringComparison.Ordinal));

            return Task.FromResult(hasClaim ? AuthorizationResult.Success() : AuthorizationResult.Failed());
        }
    }
}
