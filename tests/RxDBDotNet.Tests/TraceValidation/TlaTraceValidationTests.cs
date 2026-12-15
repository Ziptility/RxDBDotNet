// tests/RxDBDotNet.Tests/TraceValidation/TlaTraceValidationTests.cs

using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Security.Claims;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using FluentAssertions;
using HotChocolate;
using HotChocolate.Execution;
using HotChocolate.Subscriptions;
using Microsoft.Extensions.DependencyInjection;
using RxDBDotNet.Diagnostics;
using RxDBDotNet.Documents;
using RxDBDotNet.Extensions;
using RxDBDotNet.Models;
using RxDBDotNet.Security;
using RxDBDotNet.Services;
using RxDBDotNet.Tests.Subscriptions;
using IOPath = System.IO.Path;

namespace RxDBDotNet.Tests.TraceValidation;

public sealed class TraceProtocolDocument : IReplicatedDocument, IEquatable<TraceProtocolDocument>
{
    public Guid Id { get; set; }
    public string Label { get; set; } = string.Empty;
    public DateTimeOffset UpdatedAt { get; set; }
    public bool IsDeleted { get; set; }
    public List<string>? Topics { get; set; }

    public bool Equals(TraceProtocolDocument? other)
    {
        if (other is null)
        {
            return false;
        }

        return Id == other.Id &&
               string.Equals(Label, other.Label, StringComparison.Ordinal) &&
               UpdatedAt == other.UpdatedAt &&
               IsDeleted == other.IsDeleted;
    }

    public override bool Equals(object? obj)
    {
        return obj is TraceProtocolDocument other && Equals(other);
    }

    public override int GetHashCode()
    {
        return HashCode.Combine(Id, Label, UpdatedAt, IsDeleted);
    }
}

[Collection("TlaTraceDiagnostics")]
public sealed class TlaTraceValidationTests
{
    private static readonly string[] TopicT1 = ["t1"];
    private static readonly string[] TopicT2 = ["t2"];
    private const string PullTraceDocQuery = """
        query PullTraceDocs($checkpoint: TraceProtocolDocumentInputCheckpoint, $limit: Int!) {
          pullTraceProtocolDocument(checkpoint: $checkpoint, limit: $limit) {
            documents {
              id
              label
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

    private const string PushTraceDocMutation = """
        mutation PushTraceDocs($input: PushTraceProtocolDocumentInput!) {
          pushTraceProtocolDocument(input: $input) {
            traceProtocolDocument {
              id
              label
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

    private const string StreamTraceDocSubscription = """
        subscription StreamTraceDocs($topics: [String!]) {
          streamTraceProtocolDocument(topics: $topics) {
            documents {
              id
              label
              topics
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

    [Fact]
    public async Task DisabledDiagnostics_ShouldKeepCurrentPushIdNullAndExecuteCleanly()
    {
        var store = new TraceDocumentStore();
        await using var provider = BuildTraceProvider(store, configureSecurity: null);
        var executor = await provider.GetRequestExecutorAsync();

        ReplicationDiagnostics.CurrentPushId.Should().BeNull();

        var docId = Guid.NewGuid();
        var request = QueryRequestBuilder.New()
            .SetQuery(PushTraceDocMutation)
            .AddVariableValue("input", new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["traceProtocolDocumentPushRow"] = new object?[]
                {
                    new Dictionary<string, object?>(StringComparer.Ordinal)
                    {
                        ["assumedMasterState"] = null,
                        ["newDocumentState"] = new Dictionary<string, object?>(StringComparer.Ordinal)
                        {
                            ["id"] = docId,
                            ["label"] = "no-trace",
                            ["updatedAt"] = DateTimeOffset.UtcNow,
                            ["isDeleted"] = false,
                            ["topics"] = TopicT1,
                        },
                    },
                },
            })
            .Create();

        var result = await executor.ExecuteAsync(request);
        using var json = JsonDocument.Parse(result.ToJson());
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());
        ReplicationDiagnostics.CurrentPushId.Should().BeNull();
    }

    [Fact]
    public async Task TieGroupPulls_LiveGraphQLTrace_ShouldValidateInTlcAndRejectTruncatedCheckpoint()
    {
        var tieTimestamp = new DateTimeOffset(2026, 4, 15, 14, 30, 0, TimeSpan.Zero).AddTicks(4_900_045);
        var sentinelTimestamp = tieTimestamp.AddMilliseconds(1);

        var doc1 = new TraceProtocolDocument
        {
            Id = Guid.Parse("00000000-0000-0000-0000-000000000001"),
            Label = "tie-1",
            UpdatedAt = tieTimestamp,
            IsDeleted = false,
            Topics = ["t1"],
        };
        var doc2 = new TraceProtocolDocument
        {
            Id = Guid.Parse("00000000-0000-0000-0000-000000000002"),
            Label = "tie-2",
            UpdatedAt = tieTimestamp,
            IsDeleted = false,
            Topics = null, // Exercises null-topics snapshot branch.
        };
        var doc3 = new TraceProtocolDocument
        {
            Id = Guid.Parse("00000000-0000-0000-0000-000000000003"),
            Label = "tie-3",
            UpdatedAt = tieTimestamp,
            IsDeleted = false,
            Topics = ["t2"],
        };
        var sentinel = new TraceProtocolDocument
        {
            Id = Guid.Parse("00000000-0000-0000-0000-000000000004"),
            Label = "sentinel",
            UpdatedAt = sentinelTimestamp,
            IsDeleted = false,
            Topics = ["t1"],
        };

        var store = new TraceDocumentStore(doc1, doc2, doc3, sentinel);
        await using var provider = BuildTraceProvider(store, configureSecurity: null);
        var executor = await provider.GetRequestExecutorAsync();

        var clients = new Dictionary<string, TlaTraceClientProfile>(StringComparer.Ordinal)
        {
            ["reader"] = new(["Read"], Pull: true),
        };

        using var recorder = new TlaTraceRecorder(
            "live-graphql-tie-group-pulls",
            nameof(TraceProtocolDocument),
            clients,
            principal => principal?.FindFirst("client")?.Value ?? "reader",
            doc => ((TraceProtocolDocument)doc).Label);

        foreach (var seed in new[] { doc1, doc2, doc3, sentinel })
        {
            recorder.AddInitialDocument(new TlaTraceDocumentSeed(
                seed.Id,
                seed.UpdatedAt,
                seed.IsDeleted,
                seed.Topics ?? [],
                seed.Label));
        }

        recorder.SetInitialCheckpoint("reader", null);

        var readerPrincipal = CreatePrincipal("reader", "Read");
        Dictionary<string, object?>? checkpoint = null;
        var deliveredIds = new List<Guid>();

        for (var i = 0; i < 6; i++)
        {
            var request = QueryRequestBuilder.New()
                .SetQuery(PullTraceDocQuery)
                .AddVariableValue("checkpoint", checkpoint)
                .AddVariableValue("limit", 1)
                .SetGlobalState(nameof(ClaimsPrincipal), readerPrincipal)
                .Create();

            var result = await executor.ExecuteAsync(request);
            using var json = JsonDocument.Parse(result.ToJson());
            json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());

            var bulk = json.RootElement.GetProperty("data").GetProperty("pullTraceProtocolDocument");
            var docs = bulk.GetProperty("documents").EnumerateArray().ToList();
            var cpJson = bulk.GetProperty("checkpoint");

            if (docs.Count == 0)
            {
                break;
            }

            deliveredIds.Add(docs[0].GetProperty("id").GetGuid());
            checkpoint = new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["lastDocumentId"] = cpJson.GetProperty("lastDocumentId").GetString(),
                ["updatedAt"] = cpJson.GetProperty("updatedAt").GetString(),
            };
        }

        deliveredIds.Should().Equal(doc1.Id, doc2.Id, doc3.Id, sentinel.Id);
        recorder.ObservedPullEvents.Should().Be(5);

        var traceDir = CreateTempTraceDir();
        try
        {
            var validPath = await recorder.WriteNdjsonAsync(traceDir);
            await TlaTraceValidatorRunner.ValidateTraceAsync(validPath);

            // Negative regression: tamper the first pull's outCp to millisecond-truncated .4900000Z.
            var lines = (await File.ReadAllLinesAsync(validPath)).ToList();
            lines[1] = lines[1].Replace("2026-04-15T14:30:00.4900045Z", "2026-04-15T14:30:00.4900000Z", StringComparison.Ordinal);
            var tamperedPath = IOPath.Combine(traceDir, "tampered-truncated-checkpoint.ndjson");
            await File.WriteAllLinesAsync(tamperedPath, lines);

            await TlaTraceValidatorRunner.ValidateTraceAsync(tamperedPath, expectFailure: "CheckpointMonotonicity");
        }
        finally
        {
            CleanupTempDir(traceDir);
        }
    }

    [Fact]
    public async Task PushReadAuthDenial_And_MixedBatchPartialDenial_LiveGraphQLTrace_ShouldValidateInTlc()
    {
        var t0 = new DateTimeOffset(2026, 4, 15, 15, 0, 0, TimeSpan.Zero);
        var doc1 = new TraceProtocolDocument
        {
            Id = Guid.Parse("00000000-0000-0000-0000-000000000001"),
            Label = "existing-v1",
            UpdatedAt = t0,
            IsDeleted = false,
            Topics = ["t1"],
        };
        var doc3Id = Guid.Parse("00000000-0000-0000-0000-000000000003");

        var store = new TraceDocumentStore(doc1);
        await using var provider = BuildTraceProvider(
            store,
            configureSecurity: sec => sec
                .RequirePolicyToRead("PermRead")
                .RequirePolicyToCreate("PermCreate")
                .RequirePolicyToUpdate("PermUpdate")
                .RequirePolicyToDelete("PermDelete"));
        var executor = await provider.GetRequestExecutorAsync();

        var clients = new Dictionary<string, TlaTraceClientProfile>(StringComparer.Ordinal)
        {
            ["unauth"] = new([]),
            ["creator"] = new(["Read", "Create"]),
        };

        using var recorder = new TlaTraceRecorder(
            "live-graphql-auth-boundaries",
            nameof(TraceProtocolDocument),
            clients,
            principal => principal?.FindFirst("client")?.Value ?? "unauth",
            doc => ((TraceProtocolDocument)doc).Label);

        recorder.AddInitialDocument(new TlaTraceDocumentSeed(doc1.Id, doc1.UpdatedAt, doc1.IsDeleted, ["t1"], doc1.Label));

        // 1. Unauthenticated / no-Read caller attempts conflict-triggering push -> denied before categorize.
        var unauthPrincipal = CreatePrincipal("unauth");
        var unauthResult = await ExecutePushAsync(
            executor,
            unauthPrincipal,
            [
                new Dictionary<string, object?>(StringComparer.Ordinal)
                {
                    ["assumedMasterState"] = null,
                    ["newDocumentState"] = ToDocInput(doc1.Id, "probe", t0, false, ["t1"]),
                },
            ]);
        AssertPushErrorType(unauthResult, "UnauthorizedAccessError");

        // 2. Creator (Read + Create, NO Delete) pushes mixed batch [null, Create(doc3), SoftDelete(doc1)].
        // Including a null push row also verifies null-row skipping in CreatePushRowSnapshots.
        var creatorPrincipal = CreatePrincipal("creator", "Read", "Create");
        var creatorResult = await ExecutePushAsync(
            executor,
            creatorPrincipal,
            [
                null,
                new Dictionary<string, object?>(StringComparer.Ordinal)
                {
                    ["assumedMasterState"] = null,
                    ["newDocumentState"] = ToDocInput(doc3Id, "new-doc3", t0, false, ["t1"]),
                },
                new Dictionary<string, object?>(StringComparer.Ordinal)
                {
                    ["assumedMasterState"] = ToDocInput(doc1.Id, doc1.Label, doc1.UpdatedAt, false, ["t1"]),
                    ["newDocumentState"] = ToDocInput(doc1.Id, "del-doc1", t0, true, ["t1"]),
                },
            ]);
        AssertPushErrorType(creatorResult, "UnauthorizedAccessError");

        store.MutatingCallCount.Should().Be(0, "neither denied push may invoke any mutating service method");
        recorder.ObservedPushAuthFailedEvents.Should().Be(2);
        recorder.ObservedPushCategorizedEvents.Should().Be(1);
        recorder.ObservedPushAppliedEvents.Should().Be(0);

        var traceDir = CreateTempTraceDir();
        try
        {
            var validPath = await recorder.WriteNdjsonAsync(traceDir);
            await TlaTraceValidatorRunner.ValidateTraceAsync(validPath);

            // Negative regression 1: tamper PushReadDenied to disclose doc1 -> NoUnauthorizedDisclosure.
            var lines = (await File.ReadAllLinesAsync(validPath)).ToList();
            var leakLines = lines.ToList();
            leakLines[1] = leakLines[1].Replace(
                "\"disclosedIds\":[]",
                $"\"disclosedIds\":[\"{doc1.Id:D}\"]",
                StringComparison.Ordinal);
            var leakPath = IOPath.Combine(traceDir, "tampered-unauth-leak.ndjson");
            await File.WriteAllLinesAsync(leakPath, leakLines);
            await TlaTraceValidatorRunner.ValidateTraceAsync(leakPath, expectFailure: "NoUnauthorizedDisclosure");

            // Negative regression 2: tamper PushWriteDenied to record staged partial create doc3 -> NoPartialBatchWrite.
            var partialLines = lines.ToList();
            partialLines[3] = partialLines[3].Replace(
                "\"stagedWrites\":[]",
                $"\"stagedWrites\":[\"{doc3Id:D}\"]",
                StringComparison.Ordinal);
            var partialPath = IOPath.Combine(traceDir, "tampered-partial-write.ndjson");
            await File.WriteAllLinesAsync(partialPath, partialLines);
            await TlaTraceValidatorRunner.ValidateTraceAsync(partialPath, expectFailure: "NoPartialBatchWrite");
        }
        finally
        {
            CleanupTempDir(traceDir);
        }
    }

    [Fact]
    public async Task ConcurrentOccConflictAndRetry_LiveGraphQLTrace_ShouldValidateInTlcAndRejectLostUpdate()
    {
        var t0 = new DateTimeOffset(2026, 4, 15, 16, 0, 0, TimeSpan.Zero);
        var doc1 = new TraceProtocolDocument
        {
            Id = Guid.Parse("00000000-0000-0000-0000-000000000001"),
            Label = "v1",
            UpdatedAt = t0,
            IsDeleted = false,
            Topics = ["t1"],
        };

        var store = new TraceDocumentStore(doc1);
        store.ArmTwoPartyBarrier(doc1.Id);

        await using var provider = BuildTraceProvider(store, configureSecurity: null);
        var executor = await provider.GetRequestExecutorAsync();

        var clients = new Dictionary<string, TlaTraceClientProfile>(StringComparer.Ordinal)
        {
            ["writerA"] = new(["Read", "Create", "Update", "Delete"], Pull: true),
            ["writerB"] = new(["Read", "Create", "Update", "Delete"], Pull: true),
        };

        using var recorder = new TlaTraceRecorder(
            "live-graphql-occ-barrier-race",
            nameof(TraceProtocolDocument),
            clients,
            principal => principal?.FindFirst("client")?.Value ?? "writerA",
            doc => ((TraceProtocolDocument)doc).Label);

        recorder.AddInitialDocument(new TlaTraceDocumentSeed(doc1.Id, doc1.UpdatedAt, doc1.IsDeleted, ["t1"], doc1.Label));
        recorder.SetInitialCheckpoint("writerA", new TlaTraceCheckpointSeed(doc1.Id, doc1.UpdatedAt));
        recorder.SetInitialCheckpoint("writerB", new TlaTraceCheckpointSeed(doc1.Id, doc1.UpdatedAt));

        var assumedV1 = ToDocInput(doc1.Id, doc1.Label, doc1.UpdatedAt, false, ["t1"]);
        var pushATask = ExecutePushAsync(
            executor,
            CreatePrincipal("writerA", "Read", "Create", "Update", "Delete"),
            [
                new Dictionary<string, object?>(StringComparer.Ordinal)
                {
                    ["assumedMasterState"] = assumedV1,
                    ["newDocumentState"] = ToDocInput(doc1.Id, "v2-a", DateTimeOffset.UtcNow, false, ["t1"]),
                },
            ]);
        var pushBTask = ExecutePushAsync(
            executor,
            CreatePrincipal("writerB", "Read", "Create", "Update", "Delete"),
            [
                new Dictionary<string, object?>(StringComparer.Ordinal)
                {
                    ["assumedMasterState"] = assumedV1,
                    ["newDocumentState"] = ToDocInput(doc1.Id, "v2-b", DateTimeOffset.UtcNow, false, ["t1"]),
                },
            ]);

        var raceResults = await Task.WhenAll(pushATask, pushBTask);
        store.DisarmBarrier();

        var winningIndex = GetPushConflicts(raceResults[0]).Count == 0 ? 0 : 1;
        var losingIndex = 1 - winningIndex;
        var losingClient = losingIndex == 0 ? "writerA" : "writerB";
        var conflicts = GetPushConflicts(raceResults[losingIndex]);
        conflicts.Should().ContainSingle();

        // Losing writer retries cleanly against the returned winning conflict document.
        var winningConflict = conflicts[0];
        var retryResult = await ExecutePushAsync(
            executor,
            CreatePrincipal(losingClient, "Read", "Create", "Update", "Delete"),
            [
                new Dictionary<string, object?>(StringComparer.Ordinal)
                {
                    ["assumedMasterState"] = new Dictionary<string, object?>(StringComparer.Ordinal)
                    {
                        ["id"] = winningConflict.Id,
                        ["label"] = winningConflict.Label,
                        ["updatedAt"] = winningConflict.UpdatedAt,
                        ["isDeleted"] = winningConflict.IsDeleted,
                        ["topics"] = winningConflict.Topics,
                    },
                    ["newDocumentState"] = ToDocInput(doc1.Id, "v3-merged", DateTimeOffset.UtcNow, false, ["t1"]),
                },
            ]);
        GetPushConflicts(retryResult).Should().BeEmpty();

        recorder.ObservedPushCommittedEvents.Should().Be(2);
        recorder.ObservedPushConcurrencyConflictEvents.Should().Be(1);

        var traceDir = CreateTempTraceDir();
        try
        {
            var validPath = await recorder.WriteNdjsonAsync(traceDir);
            await TlaTraceValidatorRunner.ValidateTraceAsync(validPath);

            // Negative regression: tamper the OccConflict event into a silent Committed overwrite -> NoLostCommittedUpdate.
            var lines = (await File.ReadAllLinesAsync(validPath)).ToList();
            var occLineIdx = lines.FindIndex(l => l.Contains("\"outcome\":\"OccConflict\"", StringComparison.Ordinal));
            occLineIdx.Should().BeGreaterThan(0);
            var tamperedLines = lines.Take(occLineIdx + 1).ToList();
            tamperedLines[occLineIdx] = JsonSerializer.Serialize(new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["kind"] = "event",
                ["action"] = "PushCommit",
                ["client"] = losingClient,
                ["outcome"] = "Committed",
                ["commitTs"] = DateTimeOffset.UtcNow.AddSeconds(5).ToString("yyyy-MM-ddTHH:mm:ss.fffffffZ", CultureInfo.InvariantCulture),
            });
            var tamperedPath = IOPath.Combine(traceDir, "tampered-lost-update.ndjson");
            await File.WriteAllLinesAsync(tamperedPath, tamperedLines);

            await TlaTraceValidatorRunner.ValidateTraceAsync(tamperedPath, expectFailure: "NoLostCommittedUpdate");
        }
        finally
        {
            CleanupTempDir(traceDir);
        }
    }

    [Fact]
    public async Task TopicFilteredAndUnfilteredSubscriptions_LiveGraphQLTrace_ShouldValidateInTlc()
    {
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<TraceProtocolDocument>>(new TraceDocumentStore());
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<TraceProtocolDocument>()
            .AddInMemorySubscriptions();
        var readiness = ReadinessSignalingTopicEventReceiver.Decorate(services, expectedSubscribers: 3);

        await using var provider = services.BuildServiceProvider();
        var executor = await provider.GetRequestExecutorAsync();
        var eventSender = provider.GetRequiredService<ITopicEventSender>();

        var t0 = new DateTimeOffset(2026, 4, 15, 17, 0, 0, TimeSpan.Zero);
        var doc1 = new TraceProtocolDocument
        {
            Id = Guid.Parse("00000000-0000-0000-0000-000000000001"),
            Label = "topic-t1",
            UpdatedAt = t0,
            IsDeleted = false,
            Topics = ["t1"],
        };
        var doc2 = new TraceProtocolDocument
        {
            Id = Guid.Parse("00000000-0000-0000-0000-000000000002"),
            Label = "topic-t2",
            UpdatedAt = t0,
            IsDeleted = false,
            Topics = ["t2"],
        };
        var docBoth = new TraceProtocolDocument
        {
            Id = Guid.Parse("00000000-0000-0000-0000-000000000003"),
            Label = "topic-both",
            UpdatedAt = t0,
            IsDeleted = false,
            Topics = ["t1", "t2"],
        };
        var docNoTopic = new TraceProtocolDocument
        {
            Id = Guid.Parse("00000000-0000-0000-0000-000000000004"),
            Label = "topic-none",
            UpdatedAt = t0,
            IsDeleted = false,
            Topics = null,
        };

        var clients = new Dictionary<string, TlaTraceClientProfile>(StringComparer.Ordinal)
        {
            ["subT1"] = new(["Read"], Subscriber: true, SubTopics: ["t1"], SubUnfiltered: false),
            ["subT2"] = new(["Read"], Subscriber: true, SubTopics: ["t2"], SubUnfiltered: false),
            ["subAll"] = new(["Read"], Subscriber: true, SubTopics: [], SubUnfiltered: true),
        };

        using var recorder = new TlaTraceRecorder(
            "live-graphql-topic-subscriptions",
            nameof(TraceProtocolDocument),
            clients,
            principal => principal?.FindFirst("client")?.Value ?? "anonymous",
            doc => ((TraceProtocolDocument)doc).Label);

        foreach (var seed in new[] { doc1, doc2, docBoth, docNoTopic })
        {
            recorder.AddInitialDocument(new TlaTraceDocumentSeed(seed.Id, seed.UpdatedAt, seed.IsDeleted, seed.Topics ?? [], seed.Label));
        }

        var streamT1 = (await ExecuteSubscribeAsync(executor, CreatePrincipal("subT1", "Read"), ["t1"])).ExpectResponseStream();
        var streamT2 = (await ExecuteSubscribeAsync(executor, CreatePrincipal("subT2", "Read"), ["t2"])).ExpectResponseStream();
        var streamAll = (await ExecuteSubscribeAsync(executor, CreatePrincipal("subAll", "Read"), topics: null)).ExpectResponseStream();

        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        await using var enumT1 = streamT1.ReadResultsAsync().GetAsyncEnumerator(cts.Token);
        await using var enumT2 = streamT2.ReadResultsAsync().GetAsyncEnumerator(cts.Token);
        await using var enumAll = streamAll.ReadResultsAsync().GetAsyncEnumerator(cts.Token);

        var nextT1 = enumT1.MoveNextAsync().AsTask();
        var nextT2 = enumT2.MoveNextAsync().AsTask();
        var nextAll = enumAll.MoveNextAsync().AsTask();

        await readiness.WaitAllSubscribedAsync(cts.Token);

        var sharedBulk = new DocumentPullBulk<TraceProtocolDocument>
        {
            Documents = [doc1, doc2, docBoth, docNoTopic],
            Checkpoint = new Checkpoint { LastDocumentId = docNoTopic.Id, UpdatedAt = t0 },
        };

        recorder.RecordSubscriptionBroadcast(
        [
            new TlaTraceDocumentSeed(doc1.Id, t0, false, ["t1"], doc1.Label),
            new TlaTraceDocumentSeed(doc2.Id, t0, false, ["t2"], doc2.Label),
            new TlaTraceDocumentSeed(docBoth.Id, t0, false, ["t1", "t2"], docBoth.Label),
            new TlaTraceDocumentSeed(docNoTopic.Id, t0, false, [], docNoTopic.Label),
        ]);
        await eventSender.SendAsync($"Stream_{nameof(TraceProtocolDocument)}", sharedBulk, cts.Token);

        (await nextT1).Should().BeTrue();
        (await nextT2).Should().BeTrue();
        (await nextAll).Should().BeTrue();

        recorder.ObservedSubscriptionDeliveredEvents.Should().Be(3);

        var traceDir = CreateTempTraceDir();
        try
        {
            var validPath = await recorder.WriteNdjsonAsync(traceDir);
            await TlaTraceValidatorRunner.ValidateTraceAsync(validPath);

            // Negative regression: inject out-of-scope doc2 into subT1's delivery -> NoUnauthorizedDisclosure.
            var lines = (await File.ReadAllLinesAsync(validPath)).ToList();
            var subT1Idx = lines.FindIndex(l => l.Contains("\"client\":\"subT1\"", StringComparison.Ordinal));
            subT1Idx.Should().BeGreaterThan(0);
            lines[subT1Idx] = JsonSerializer.Serialize(new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["kind"] = "event",
                ["action"] = "DeliverSubscription",
                ["client"] = "subT1",
                ["deliveredDocs"] = new[]
                {
                    new Dictionary<string, object?>(StringComparer.Ordinal)
                    {
                        ["id"] = doc2.Id.ToString("D"),
                        ["topics"] = TopicT2,
                    },
                },
            });
            var tamperedPath = IOPath.Combine(traceDir, "tampered-sub-scope-leak.ndjson");
            await File.WriteAllLinesAsync(tamperedPath, lines);

            await TlaTraceValidatorRunner.ValidateTraceAsync(tamperedPath, expectFailure: "NoUnauthorizedDisclosure");
        }
        finally
        {
            CleanupTempDir(traceDir);
        }
    }

    private static ServiceProvider BuildTraceProvider(
        TraceDocumentStore store,
        Action<Configuration.DocumentSecurityOptions<TraceProtocolDocument>>? configureSecurity)
    {
        var services = new ServiceCollection();
        services.AddLogging();
        services.AddSingleton<IDocumentService<TraceProtocolDocument>>(store);
        services.AddAuthorizationBuilder()
            .AddPolicy("PermRead", policy => policy.RequireClaim("perm", "Read"))
            .AddPolicy("PermCreate", policy => policy.RequireClaim("perm", "Create"))
            .AddPolicy("PermUpdate", policy => policy.RequireClaim("perm", "Update"))
            .AddPolicy("PermDelete", policy => policy.RequireClaim("perm", "Delete"));

        services.AddGraphQLServer()
            .AddAuthorization()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<TraceProtocolDocument>(options => configureSecurity?.Invoke(options.Security))
            .AddInMemorySubscriptions();

        return services.BuildServiceProvider();
    }

    private static ClaimsPrincipal CreatePrincipal(string clientName, params string[] perms)
    {
        var claims = new List<Claim> { new("client", clientName) };
        foreach (var perm in perms)
        {
            claims.Add(new Claim("perm", perm));
        }

        return new ClaimsPrincipal(new ClaimsIdentity(claims, authenticationType: "TraceTest"));
    }

    private static Dictionary<string, object?> ToDocInput(
        Guid id,
        string label,
        DateTimeOffset updatedAt,
        bool isDeleted,
        List<string>? topics)
    {
        return new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["id"] = id,
            ["label"] = label,
            ["updatedAt"] = updatedAt,
            ["isDeleted"] = isDeleted,
            ["topics"] = topics,
        };
    }

    private static Task<IExecutionResult> ExecutePushAsync(
        IRequestExecutor executor,
        ClaimsPrincipal principal,
        object?[] pushRows)
    {
        var request = QueryRequestBuilder.New()
            .SetQuery(PushTraceDocMutation)
            .AddVariableValue("input", new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["traceProtocolDocumentPushRow"] = pushRows,
            })
            .SetGlobalState(nameof(ClaimsPrincipal), principal)
            .Create();

        return executor.ExecuteAsync(request);
    }

    private static Task<IExecutionResult> ExecuteSubscribeAsync(
        IRequestExecutor executor,
        ClaimsPrincipal principal,
        List<string>? topics)
    {
        var request = QueryRequestBuilder.New()
            .SetQuery(StreamTraceDocSubscription)
            .AddVariableValue("topics", topics)
            .SetGlobalState(nameof(ClaimsPrincipal), principal)
            .Create();

        return executor.ExecuteAsync(request);
    }

    private static void AssertPushErrorType(IExecutionResult result, string expectedTypeName)
    {
        using var json = JsonDocument.Parse(result.ToJson());
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());
        var payload = json.RootElement.GetProperty("data").GetProperty("pushTraceProtocolDocument");
        payload.GetProperty("traceProtocolDocument").GetArrayLength().Should().Be(0);
        var errors = payload.GetProperty("errors").EnumerateArray().ToList();
        errors.Should().ContainSingle();
        errors[0].GetProperty("__typename").GetString().Should().Be(expectedTypeName);
    }

    private static List<TraceProtocolDocument> GetPushConflicts(IExecutionResult result)
    {
        using var json = JsonDocument.Parse(result.ToJson());
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());
        var payload = json.RootElement.GetProperty("data").GetProperty("pushTraceProtocolDocument");
        if (payload.TryGetProperty("errors", out var errorsProp) && errorsProp.ValueKind == JsonValueKind.Array)
        {
            errorsProp.GetArrayLength().Should().Be(0, json.RootElement.GetRawText());
        }

        var conflicts = new List<TraceProtocolDocument>();
        foreach (var item in payload.GetProperty("traceProtocolDocument").EnumerateArray())
        {
            conflicts.Add(new TraceProtocolDocument
            {
                Id = item.GetProperty("id").GetGuid(),
                Label = item.GetProperty("label").GetString() ?? string.Empty,
                UpdatedAt = DateTimeOffset.Parse(item.GetProperty("updatedAt").GetString()!, CultureInfo.InvariantCulture),
                IsDeleted = item.GetProperty("isDeleted").GetBoolean(),
                Topics = item.GetProperty("topics").ValueKind == JsonValueKind.Null
                    ? null
                    : item.GetProperty("topics").EnumerateArray().Select(t => t.GetString()!).ToList(),
            });
        }

        return conflicts;
    }

    private static string CreateTempTraceDir()
    {
        var path = IOPath.Combine(IOPath.GetTempPath(), $"rxdb-tla-traces-{Guid.NewGuid():N}");
        Directory.CreateDirectory(path);
        return path;
    }

    private static void CleanupTempDir(string path)
    {
        if (Directory.Exists(path))
        {
            Directory.Delete(path, recursive: true);
        }
    }

    private sealed class TraceDocumentStore : IDocumentService<TraceProtocolDocument>
    {
        private readonly object _sync = new();
        private readonly Dictionary<Guid, (TraceProtocolDocument Doc, int Version)> _committed = [];
        private readonly AsyncLocal<Dictionary<Guid, int>?> _observedVersions = new();
        private readonly AsyncLocal<List<TraceProtocolDocument>?> _stagedWrites = new();
        private Guid? _barrierDocId;
        private int _barrierReadArrivals;
        private int _barrierWriteArrivals;
        private int _firstWriterClaimed;
        private TaskCompletionSource? _bothRead;
        private TaskCompletionSource? _bothCategorized;
        private TaskCompletionSource? _firstWriterCommitted;
        private DateTimeOffset _nextTimestamp = new(2026, 4, 15, 16, 0, 1, TimeSpan.Zero);

        public int MutatingCallCount { get; private set; }

        public TraceDocumentStore(params TraceProtocolDocument[] initialDocuments)
        {
            foreach (var doc in initialDocuments)
            {
                _committed[doc.Id] = (Clone(doc), 1);
            }
        }

        public void ArmTwoPartyBarrier(Guid documentId)
        {
            lock (_sync)
            {
                _barrierDocId = documentId;
                _barrierReadArrivals = 0;
                _barrierWriteArrivals = 0;
                _firstWriterClaimed = 0;
                _bothRead = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
                _bothCategorized = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
                _firstWriterCommitted = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            }
        }

        public void DisarmBarrier()
        {
            TaskCompletionSource? r1;
            TaskCompletionSource? r2;
            TaskCompletionSource? r3;
            lock (_sync)
            {
                _barrierDocId = null;
                r1 = _bothRead;
                r2 = _bothCategorized;
                r3 = _firstWriterCommitted;
                _bothRead = null;
                _bothCategorized = null;
                _firstWriterCommitted = null;
            }

            r1?.TrySetResult();
            r2?.TrySetResult();
            r3?.TrySetResult();
        }

        public IQueryable<TraceProtocolDocument> GetQueryableDocuments()
        {
            lock (_sync)
            {
                return _committed.Values.Select(v => Clone(v.Doc)).ToList().AsQueryable();
            }
        }

        public Task<List<TraceProtocolDocument>> ExecuteQueryAsync(
            IQueryable<TraceProtocolDocument> query,
            CancellationToken cancellationToken)
        {
            return Task.FromResult(query.ToList());
        }

        public async Task<TraceProtocolDocument?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken)
        {
            TraceProtocolDocument? snapshot;
            Task? readBarrier = null;
            lock (_sync)
            {
                if (_committed.TryGetValue(id, out var entry))
                {
                    snapshot = Clone(entry.Doc);
                    _observedVersions.Value?.TryAdd(id, entry.Version);
                }
                else
                {
                    snapshot = null;
                    _observedVersions.Value?.TryAdd(id, 0);
                }

                if (_barrierDocId == id && _bothRead is not null)
                {
                    _barrierReadArrivals++;
                    if (_barrierReadArrivals >= 2)
                    {
                        _bothRead.TrySetResult();
                    }
                    else
                    {
                        readBarrier = _bothRead.Task;
                    }
                }
            }

            if (readBarrier is not null)
            {
                await readBarrier.WaitAsync(TimeSpan.FromSeconds(5), cancellationToken);
            }

            return snapshot;
        }

        public async Task<List<TraceProtocolDocument>> ExecutePushAsync(
            Func<CancellationToken, Task<List<TraceProtocolDocument>>> pushAction,
            CancellationToken cancellationToken)
        {
            _observedVersions.Value = [];
            _stagedWrites.Value = [];
            try
            {
                return await pushAction(cancellationToken);
            }
            finally
            {
                _observedVersions.Value = null;
                _stagedWrites.Value = null;
            }
        }

        public Task<TraceProtocolDocument> CreateDocumentAsync(TraceProtocolDocument document, CancellationToken cancellationToken)
        {
            MutatingCallCount++;
            _stagedWrites.Value?.Add(document);
            return Task.FromResult(document);
        }

        public async Task<TraceProtocolDocument> UpdateDocumentAsync(TraceProtocolDocument document, CancellationToken cancellationToken)
        {
            Task? waitBothCategorized = null;
            Task? waitFirstCommit = null;
            lock (_sync)
            {
                if (_barrierDocId == document.Id && _bothCategorized is not null)
                {
                    _barrierWriteArrivals++;
                    if (_barrierWriteArrivals >= 2)
                    {
                        _bothCategorized.TrySetResult();
                    }
                    else
                    {
                        waitBothCategorized = _bothCategorized.Task;
                    }
                }
            }

            if (waitBothCategorized is not null)
            {
                await waitBothCategorized.WaitAsync(TimeSpan.FromSeconds(5), cancellationToken);
            }

            lock (_sync)
            {
                if (_barrierDocId == document.Id && _firstWriterCommitted is not null)
                {
                    if (_firstWriterClaimed == 0)
                    {
                        _firstWriterClaimed = 1;
                    }
                    else
                    {
                        waitFirstCommit = _firstWriterCommitted.Task;
                    }
                }
            }

            if (waitFirstCommit is not null)
            {
                await waitFirstCommit.WaitAsync(TimeSpan.FromSeconds(5), cancellationToken);
            }

            MutatingCallCount++;
            _stagedWrites.Value?.Add(document);
            return document;
        }

        public Task<TraceProtocolDocument> MarkAsDeletedAsync(TraceProtocolDocument document, CancellationToken cancellationToken)
        {
            MutatingCallCount++;
            _stagedWrites.Value?.Add(document);
            return Task.FromResult(document);
        }

        public bool AreDocumentsEqual(TraceProtocolDocument document1, TraceProtocolDocument document2)
        {
            return document1.Equals(document2);
        }

        public Task SaveChangesAsync(CancellationToken cancellationToken)
        {
            var observed = _observedVersions.Value ?? [];
            var staged = _stagedWrites.Value ?? [];
            TaskCompletionSource? releaseSecond = null;

            lock (_sync)
            {
                var conflictingIds = new List<Guid>();
                foreach (var doc in staged)
                {
                    var currentVer = _committed.TryGetValue(doc.Id, out var entry) ? entry.Version : 0;
                    var seenVer = observed.GetValueOrDefault(doc.Id, 0);
                    if (currentVer != seenVer)
                    {
                        conflictingIds.Add(doc.Id);
                    }
                }

                if (conflictingIds.Count > 0)
                {
                    throw new DocumentConcurrencyException("OCC conflict detected.", conflictingIds);
                }

                _nextTimestamp = _nextTimestamp.AddSeconds(1);
                var commitTs = _nextTimestamp;
                foreach (var doc in staged)
                {
                    doc.UpdatedAt = commitTs;
                    var nextVer = _committed.TryGetValue(doc.Id, out var entry) ? entry.Version + 1 : 1;
                    _committed[doc.Id] = (Clone(doc), nextVer);
                }

                releaseSecond = _firstWriterCommitted;
            }

            releaseSecond?.TrySetResult();
            return Task.CompletedTask;
        }

        private static TraceProtocolDocument Clone(TraceProtocolDocument source)
        {
            return new TraceProtocolDocument
            {
                Id = source.Id,
                Label = source.Label,
                UpdatedAt = source.UpdatedAt,
                IsDeleted = source.IsDeleted,
                Topics = source.Topics is null ? null : [.. source.Topics],
            };
        }
    }
}
