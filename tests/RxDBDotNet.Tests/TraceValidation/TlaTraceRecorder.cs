// tests/RxDBDotNet.Tests/TraceValidation/TlaTraceRecorder.cs

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Security.Claims;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using FluentAssertions;
using RxDBDotNet.Diagnostics;
using RxDBDotNet.Documents;
using RxDBDotNet.Models;
using RxDBDotNet.Security;
using RxDBDotNet.SqlServer;

namespace RxDBDotNet.Tests.TraceValidation;

internal sealed record TlaTraceClientProfile(
    IReadOnlyList<string> Perms,
    bool Pull = false,
    bool Subscriber = false,
    IReadOnlyList<string>? SubTopics = null,
    bool SubUnfiltered = false);

internal sealed record TlaTraceDocumentSeed(
    Guid Id,
    DateTimeOffset UpdatedAt,
    bool IsDeleted,
    IReadOnlyList<string> Topics,
    string Value);

internal sealed record TlaTraceCheckpointSeed(
    Guid LastDocumentId,
    DateTimeOffset UpdatedAt);

internal static class DiagnosticListenerTestGate
{
    private static readonly SemaphoreSlim Gate = new(1, 1);

    public static IDisposable Enter()
    {
        Gate.Wait();
        return new ReleaseHandle();
    }

    public static async Task<IDisposable> EnterAsync(CancellationToken cancellationToken = default)
    {
        await Gate.WaitAsync(cancellationToken).ConfigureAwait(false);
        return new ReleaseHandle();
    }

    private sealed class ReleaseHandle : IDisposable
    {
        private int _released;

        public void Dispose()
        {
            if (Interlocked.Exchange(ref _released, 1) == 0)
            {
                Gate.Release();
            }
        }
    }
}

internal sealed class TlaTraceRecorder : IDisposable
{
    private readonly object _sync = new();
    private readonly string _scenario;
    private readonly string _documentTypeFilter;
    private readonly bool _useSqlServerCommitTimestamps;
    private readonly Func<ClaimsPrincipal?, string> _resolveClientName;
    private readonly Func<IReplicatedDocument, string> _resolveDocumentValue;
    private readonly Func<Guid, bool>? _documentIdFilter;
    private readonly Action? _onPushCommitRecorded;
    private readonly Dictionary<string, TlaTraceClientProfile> _clients;
    private readonly List<TlaTraceDocumentSeed> _initialDocuments = [];
    private readonly Dictionary<string, TlaTraceCheckpointSeed?> _initialCheckpoints = new(StringComparer.Ordinal);
    private readonly List<Dictionary<string, object?>> _events = [];
    private readonly Dictionary<Guid, string> _pushClientsById = [];
    private readonly Dictionary<Guid, List<Guid>> _observedReadsByPushId = [];
    private readonly Dictionary<Guid, List<Guid>> _observedStagedWritesByPushId = [];
    private readonly HashSet<Guid> _sqlServerRolledBackPushes = [];
    private readonly List<IDisposable> _subscriptions = [];
    private readonly IDisposable _diagnosticGate;
    private readonly IDisposable _allListenersSubscription;
    private int _disposed;

    public int ObservedPullEvents { get; private set; }
    public int ObservedPushAuthFailedEvents { get; private set; }
    public int ObservedPushCategorizedEvents { get; private set; }
    public int ObservedPushAppliedEvents { get; private set; }
    public int ObservedPushCommittedEvents { get; private set; }
    public int ObservedPushConcurrencyConflictEvents { get; private set; }
    public int ObservedSubscriptionDeliveredEvents { get; private set; }
    public int ObservedSqlServerCommittedEvents { get; private set; }
    public int ObservedSqlServerRolledBackEvents { get; private set; }

    public TlaTraceRecorder(
        string scenario,
        string documentTypeFilter,
        Dictionary<string, TlaTraceClientProfile> clients,
        Func<ClaimsPrincipal?, string> resolveClientName,
        Func<IReplicatedDocument, string> resolveDocumentValue,
        bool useSqlServerCommitTimestamps = false,
        Func<Guid, bool>? documentIdFilter = null,
        Action? onPushCommitRecorded = null)
    {
        _scenario = scenario;
        _documentTypeFilter = documentTypeFilter;
        _clients = new Dictionary<string, TlaTraceClientProfile>(clients, StringComparer.Ordinal);
        _resolveClientName = resolveClientName;
        _resolveDocumentValue = resolveDocumentValue;
        _useSqlServerCommitTimestamps = useSqlServerCommitTimestamps;
        _documentIdFilter = documentIdFilter;
        _onPushCommitRecorded = onPushCommitRecorded;

        _diagnosticGate = DiagnosticListenerTestGate.Enter();
        try
        {
            _allListenersSubscription = DiagnosticListener.AllListeners.Subscribe(new AllListenersObserver(this));
        }
        catch
        {
            _diagnosticGate.Dispose();
            throw;
        }
    }

    public void RecordServiceDocumentRead(Guid? pushId, Guid documentId)
    {
        if (!pushId.HasValue || (_documentIdFilter is not null && !_documentIdFilter(documentId)))
        {
            return;
        }

        lock (_sync)
        {
            if (!_observedReadsByPushId.TryGetValue(pushId.Value, out var reads))
            {
                reads = [];
                _observedReadsByPushId[pushId.Value] = reads;
            }

            if (!reads.Contains(documentId))
            {
                reads.Add(documentId);
            }
        }
    }

    public void RecordServiceStagedWrite(Guid? pushId, Guid documentId)
    {
        if (!pushId.HasValue || (_documentIdFilter is not null && !_documentIdFilter(documentId)))
        {
            return;
        }

        lock (_sync)
        {
            if (!_observedStagedWritesByPushId.TryGetValue(pushId.Value, out var writes))
            {
                writes = [];
                _observedStagedWritesByPushId[pushId.Value] = writes;
            }

            writes.Add(documentId);
        }
    }

    public void AddInitialDocument(TlaTraceDocumentSeed seed)
    {
        lock (_sync)
        {
            _initialDocuments.Add(seed);
        }
    }

    public void SetInitialCheckpoint(string clientName, TlaTraceCheckpointSeed? checkpoint)
    {
        lock (_sync)
        {
            _initialCheckpoints[clientName] = checkpoint;
        }
    }

    public void RecordSubscriptionBroadcast(IReadOnlyList<TlaTraceDocumentSeed> documents)
    {
        lock (_sync)
        {
            _events.Add(new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["kind"] = "event",
                ["action"] = "SubscriptionBroadcast",
                ["docs"] = documents.Select(d => new Dictionary<string, object?>(StringComparer.Ordinal)
                {
                    ["id"] = d.Id.ToString("D"),
                    ["value"] = d.Value,
                    ["isDeleted"] = d.IsDeleted,
                    ["topics"] = d.Topics.ToArray(),
                }).ToArray(),
            });
        }
    }

    public void RecordUncommittedTxBegin(Guid documentId, DateTimeOffset stampedTs)
    {
        lock (_sync)
        {
            _events.Add(new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["kind"] = "event",
                ["action"] = "UncommittedTxBegin",
                ["docId"] = documentId.ToString("D"),
                ["stampedTs"] = FormatTimestamp(stampedTs),
            });
        }
    }

    public void RecordUncommittedTxCommit(Guid documentId, string newValue, bool isDeleted, IReadOnlyList<string> topics)
    {
        lock (_sync)
        {
            _events.Add(new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["kind"] = "event",
                ["action"] = "UncommittedTxCommit",
                ["docId"] = documentId.ToString("D"),
                ["newVal"] = newValue,
                ["del"] = isDeleted,
                ["topics"] = topics.ToArray(),
            });
        }
    }

    public string SerializeToNdjson()
    {
        lock (_sync)
        {
            var sb = new StringBuilder();
            var header = new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["kind"] = "header",
                ["schemaVersion"] = 1,
                ["scenario"] = _scenario,
                ["clients"] = _clients.ToDictionary(
                    kvp => kvp.Key,
                    kvp => new Dictionary<string, object?>(StringComparer.Ordinal)
                    {
                        ["perms"] = kvp.Value.Perms.ToArray(),
                        ["pull"] = kvp.Value.Pull,
                        ["subscriber"] = kvp.Value.Subscriber,
                        ["subTopics"] = (kvp.Value.SubTopics ?? []).ToArray(),
                        ["subUnfiltered"] = kvp.Value.SubUnfiltered,
                    },
                    StringComparer.Ordinal),
                ["initialDocuments"] = _initialDocuments.Select(d => new Dictionary<string, object?>(StringComparer.Ordinal)
                {
                    ["id"] = d.Id.ToString("D"),
                    ["updatedAt"] = FormatTimestamp(d.UpdatedAt),
                    ["isDeleted"] = d.IsDeleted,
                    ["topics"] = d.Topics.ToArray(),
                    ["value"] = d.Value,
                }).ToArray(),
                ["initialCheckpoints"] = _initialCheckpoints.ToDictionary(
                    kvp => kvp.Key,
                    kvp => kvp.Value is null
                        ? null
                        : new Dictionary<string, object?>(StringComparer.Ordinal)
                        {
                            ["lastDocumentId"] = kvp.Value.LastDocumentId.ToString("D"),
                            ["updatedAt"] = FormatTimestamp(kvp.Value.UpdatedAt),
                        },
                    StringComparer.Ordinal),
            };

            sb.AppendLine(JsonSerializer.Serialize(header));
            foreach (var ev in _events)
            {
                sb.AppendLine(JsonSerializer.Serialize(ev));
            }

            return sb.ToString();
        }
    }

    private static readonly Encoding Utf8NoBom = new UTF8Encoding(encoderShouldEmitUTF8Identifier: false);

    public async Task<string> WriteNdjsonAsync(string directory, CancellationToken cancellationToken = default)
    {
        Directory.CreateDirectory(directory);
        var path = Path.Combine(directory, $"{_scenario}.ndjson");
        await File.WriteAllTextAsync(path, SerializeToNdjson(), Utf8NoBom, cancellationToken);
        return path;
    }

    public void Dispose()
    {
        if (Interlocked.Exchange(ref _disposed, 1) != 0)
        {
            return;
        }

        try
        {
            _allListenersSubscription.Dispose();
            lock (_sync)
            {
                foreach (var sub in _subscriptions)
                {
                    sub.Dispose();
                }

                _subscriptions.Clear();
            }
        }
        finally
        {
            _diagnosticGate.Dispose();
        }
    }

    private void AttachToListener(DiagnosticListener listener)
    {
        if (!string.Equals(listener.Name, ReplicationDiagnostics.ListenerName, StringComparison.Ordinal) &&
            !string.Equals(listener.Name, SqlServerReplicationDiagnostics.ListenerName, StringComparison.Ordinal))
        {
            return;
        }

        var sub = listener.Subscribe(new EventObserver(this));
        lock (_sync)
        {
            _subscriptions.Add(sub);
        }
    }

    private void OnEvent(KeyValuePair<string, object?> pair)
    {
        var notifyPushCommitRecorded = false;
        lock (_sync)
        {
            switch (pair.Value)
            {
                case ReplicationPullCompletedEvent pullEvent:
                    HandlePullCompleted(pullEvent);
                    break;
                case ReplicationPushAuthorizationFailedEvent authFailedEvent:
                    HandlePushAuthorizationFailed(authFailedEvent);
                    break;
                case ReplicationPushCategorizedEvent categorizedEvent:
                    HandlePushCategorized(categorizedEvent);
                    break;
                case ReplicationPushAppliedEvent appliedEvent:
                    HandlePushApplied(appliedEvent);
                    break;
                case ReplicationPushCommittedEvent committedEvent:
                    notifyPushCommitRecorded = HandlePushCommitted(committedEvent);
                    break;
                case ReplicationPushConcurrencyConflictEvent conflictEvent:
                    HandlePushConcurrencyConflict(conflictEvent);
                    break;
                case ReplicationSubscriptionDeliveredEvent subEvent:
                    HandleSubscriptionDelivered(subEvent);
                    break;
                case SqlServerPushCommittedEvent sqlCommittedEvent:
                    notifyPushCommitRecorded = HandleSqlServerPushCommitted(sqlCommittedEvent);
                    break;
                case SqlServerPushRolledBackEvent sqlRolledBackEvent:
                    HandleSqlServerPushRolledBack(sqlRolledBackEvent);
                    break;
            }
        }

        if (notifyPushCommitRecorded)
        {
            _onPushCommitRecorded?.Invoke();
        }
    }

    private bool MatchesDocumentFilter(IEnumerable<Guid> documentIds)
    {
        if (_documentIdFilter is null)
        {
            return true;
        }

        var sawAny = false;
        foreach (var id in documentIds)
        {
            sawAny = true;
            if (_documentIdFilter(id))
            {
                return true;
            }
        }

        return !sawAny;
    }

    private void HandlePullCompleted(ReplicationPullCompletedEvent ev)
    {
        if (!string.Equals(ev.DocumentType, _documentTypeFilter, StringComparison.Ordinal))
        {
            return;
        }

        var docIds = ev.Documents.Select(d => d.Id).ToArray();
        if (!MatchesDocumentFilter(docIds))
        {
            return;
        }

        // Touch all snapshot properties so every diagnostic member is exercised.
        foreach (var doc in ev.Documents)
        {
            _ = doc.UpdatedAt;
            _ = doc.IsDeleted;
            _ = doc.Topics.Count;
            _ = doc.Document.Id;
        }

        ObservedPullEvents++;
        var client = _resolveClientName(ev.Principal);

        _events.Add(new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["kind"] = "event",
            ["action"] = "Pull",
            ["client"] = client,
            ["limit"] = ev.Limit,
            ["inCp"] = FormatCheckpoint(ev.InputCheckpoint),
            ["outCp"] = FormatCheckpoint(ev.OutputCheckpoint),
            ["returnedIds"] = docIds.Select(id => id.ToString("D")).ToArray(),
        });
    }

    private void HandlePushAuthorizationFailed(ReplicationPushAuthorizationFailedEvent ev)
    {
        if (!string.Equals(ev.DocumentType, _documentTypeFilter, StringComparison.Ordinal))
        {
            return;
        }

        _ = ev.FailureType;
        ObservedPushAuthFailedEvents++;
        var client = ResolvePushClient(ev.PushId, ev.Principal);

        if (ev.Operation == Operation.Read)
        {
            var disclosedIds = ev.PushId.HasValue && _observedReadsByPushId.Remove(ev.PushId.Value, out var observedReads)
                ? observedReads.Select(id => id.ToString("D")).ToArray()
                : Array.Empty<string>();
            if (ev.PushId.HasValue)
            {
                _observedStagedWritesByPushId.Remove(ev.PushId.Value);
            }

            _events.Add(new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["kind"] = "event",
                ["action"] = "PushReadDenied",
                ["client"] = client,
                ["disclosedIds"] = disclosedIds,
            });
        }
        else
        {
            var stagedWrites = ev.PushId.HasValue && _observedStagedWritesByPushId.Remove(ev.PushId.Value, out var observedWrites)
                ? observedWrites.Select(id => id.ToString("D")).ToArray()
                : Array.Empty<string>();
            if (ev.PushId.HasValue)
            {
                _observedReadsByPushId.Remove(ev.PushId.Value);
            }

            _events.Add(new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["kind"] = "event",
                ["action"] = "PushWriteDenied",
                ["client"] = client,
                ["stagedWrites"] = stagedWrites,
            });
        }
    }

    private void HandlePushCategorized(ReplicationPushCategorizedEvent ev)
    {
        if (!string.Equals(ev.DocumentType, _documentTypeFilter, StringComparison.Ordinal))
        {
            return;
        }

        var rowDocIds = ev.Rows.Select(r => r.DocumentId).ToArray();
        if (!MatchesDocumentFilter(rowDocIds))
        {
            return;
        }

        ObservedPushCategorizedEvents++;
        var client = ResolvePushClient(ev.PushId, ev.Principal);

        var batch = ev.Rows.Select(row =>
        {
            var newSnap = row.NewDocumentState;
            var assumedSnap = row.AssumedMasterState;
            return new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["docId"] = row.DocumentId.ToString("D"),
                ["assumed"] = assumedSnap is null
                    ? null
                    : new Dictionary<string, object?>(StringComparer.Ordinal)
                    {
                        ["value"] = _resolveDocumentValue(assumedSnap.Document),
                        ["updatedAt"] = FormatTimestamp(assumedSnap.UpdatedAt),
                        ["isDeleted"] = assumedSnap.IsDeleted,
                    },
                ["newVal"] = _resolveDocumentValue(newSnap.Document),
                ["del"] = newSnap.IsDeleted,
                ["topics"] = newSnap.Topics.ToArray(),
            };
        }).ToArray();

        if (ev.Conflicts.Count > 0 && ev.PushId.HasValue)
        {
            _observedReadsByPushId.Remove(ev.PushId.Value);
            _observedStagedWritesByPushId.Remove(ev.PushId.Value);
        }

        _events.Add(new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["kind"] = "event",
            ["action"] = "PushCategorize",
            ["client"] = client,
            ["batch"] = batch,
            ["conflictIds"] = ev.Conflicts.Select(c => c.Id.ToString("D")).ToArray(),
            ["createIds"] = ev.Creates.Select(c => c.Id.ToString("D")).ToArray(),
            ["updateIds"] = ev.Updates.Select(u => u.Id.ToString("D")).ToArray(),
        });
    }

    private void HandlePushApplied(ReplicationPushAppliedEvent ev)
    {
        if (!string.Equals(ev.DocumentType, _documentTypeFilter, StringComparison.Ordinal))
        {
            return;
        }

        var stagedIds = ev.Creates.Concat(ev.Updates).Select(d => d.Id).ToArray();
        if (!MatchesDocumentFilter(stagedIds))
        {
            return;
        }

        ObservedPushAppliedEvents++;
        var client = ResolvePushClient(ev.PushId, ev.Principal);

        _events.Add(new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["kind"] = "event",
            ["action"] = "PushApply",
            ["client"] = client,
            ["stagedWrites"] = stagedIds.Select(id => id.ToString("D")).ToArray(),
        });
    }

    private bool HandlePushCommitted(ReplicationPushCommittedEvent ev)
    {
        if (!string.Equals(ev.DocumentType, _documentTypeFilter, StringComparison.Ordinal))
        {
            return false;
        }

        var allDocs = ev.Creates.Concat(ev.Updates).ToArray();
        if (!MatchesDocumentFilter(allDocs.Select(d => d.Id)))
        {
            return false;
        }

        if (ev.PushId.HasValue)
        {
            _observedReadsByPushId.Remove(ev.PushId.Value);
            _observedStagedWritesByPushId.Remove(ev.PushId.Value);
        }

        ObservedPushCommittedEvents++;
        var client = ResolvePushClient(ev.PushId, ev.Principal);

        // When SQL Server provider is active, SqlServerPushCommittedEvent provides the
        // authoritative post-commit SYSDATETIMEOFFSET() timestamp and RowVersion.
        if (_useSqlServerCommitTimestamps)
        {
            return false;
        }

        var commitTs = allDocs.Max(d => d.UpdatedAt);
        _events.Add(new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["kind"] = "event",
            ["action"] = "PushCommit",
            ["client"] = client,
            ["outcome"] = "Committed",
            ["commitTs"] = FormatTimestamp(commitTs),
        });
        return true;
    }

    private bool HandleSqlServerPushCommitted(SqlServerPushCommittedEvent ev)
    {
        if (!string.Equals(ev.DocumentType, _documentTypeFilter, StringComparison.Ordinal))
        {
            return false;
        }

        if (!MatchesDocumentFilter(ev.Documents.Select(d => d.Id)))
        {
            return false;
        }

        foreach (var doc in ev.Documents)
        {
            doc.RowVersionHex.Should().NotBeNullOrWhiteSpace("SQL Server commits must report a non-empty rowversion");
            _ = doc.IsDeleted;
            _ = doc.Topics;
            _ = doc.Document.Id;
        }

        ObservedSqlServerCommittedEvents++;
        if (!_useSqlServerCommitTimestamps || ev.Documents.Count == 0)
        {
            return false;
        }

        var client = ResolvePushClient(ev.PushId, principal: null);
        var commitTs = ev.Documents.Max(d => d.UpdatedAt);

        _events.Add(new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["kind"] = "event",
            ["action"] = "PushCommit",
            ["client"] = client,
            ["outcome"] = "Committed",
            ["commitTs"] = FormatTimestamp(commitTs),
        });
        return true;
    }

    private void HandleSqlServerPushRolledBack(SqlServerPushRolledBackEvent ev)
    {
        if (!string.Equals(ev.DocumentType, _documentTypeFilter, StringComparison.Ordinal))
        {
            return;
        }

        if (!MatchesDocumentFilter(ev.ConflictingDocumentIds))
        {
            return;
        }

        _ = ev.FailureType;
        ObservedSqlServerRolledBackEvents++;
        if (ev.PushId.HasValue)
        {
            _sqlServerRolledBackPushes.Add(ev.PushId.Value);
        }
    }

    private void HandlePushConcurrencyConflict(ReplicationPushConcurrencyConflictEvent ev)
    {
        if (!string.Equals(ev.DocumentType, _documentTypeFilter, StringComparison.Ordinal))
        {
            return;
        }

        var returnedIds = ev.ReturnedConflicts.Select(c => c.Id).ToArray();
        if (!MatchesDocumentFilter(returnedIds.Concat(ev.ConflictingDocumentIds)))
        {
            return;
        }

        ObservedPushConcurrencyConflictEvents++;
        var client = ResolvePushClient(ev.PushId, ev.Principal);
        if (ev.PushId.HasValue)
        {
            _observedReadsByPushId.Remove(ev.PushId.Value);
            _observedStagedWritesByPushId.Remove(ev.PushId.Value);
        }

        if (_useSqlServerCommitTimestamps && ev.PushId.HasValue)
        {
            _sqlServerRolledBackPushes.Should().Contain(
                ev.PushId.Value,
                "every SQL Server concurrency conflict must have rolled back its transaction first");
        }

        _events.Add(new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["kind"] = "event",
            ["action"] = "PushCommit",
            ["client"] = client,
            ["outcome"] = "OccConflict",
            ["returnedConflictIds"] = returnedIds.Select(id => id.ToString("D")).ToArray(),
        });
    }

    private void HandleSubscriptionDelivered(ReplicationSubscriptionDeliveredEvent ev)
    {
        if (!string.Equals(ev.DocumentType, _documentTypeFilter, StringComparison.Ordinal))
        {
            return;
        }

        if (!MatchesDocumentFilter(ev.Documents.Select(d => d.Id)))
        {
            return;
        }

        _ = ev.Checkpoint;
        ObservedSubscriptionDeliveredEvents++;
        var client = ResolveSubscriberName(ev.Principal, ev.SubscribedTopics);

        _events.Add(new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["kind"] = "event",
            ["action"] = "DeliverSubscription",
            ["client"] = client,
            ["deliveredDocs"] = ev.Documents.Select(d => new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["id"] = d.Id.ToString("D"),
                ["topics"] = d.Topics.ToArray(),
            }).ToArray(),
        });
    }

    private string ResolvePushClient(Guid? pushId, ClaimsPrincipal? principal)
    {
        if (pushId.HasValue && _pushClientsById.TryGetValue(pushId.Value, out var existing))
        {
            return existing;
        }

        var resolved = _resolveClientName(principal);
        if (pushId.HasValue)
        {
            _pushClientsById[pushId.Value] = resolved;
        }

        return resolved;
    }

    private string ResolveSubscriberName(ClaimsPrincipal? principal, IReadOnlyList<string> subscribedTopics)
    {
        var resolved = _resolveClientName(principal);
        if (_clients.TryGetValue(resolved, out var profile) && profile.Subscriber)
        {
            return resolved;
        }

        // Fall back to matching declared subscriber profile by topic filter when anonymous/shared test principals are used.
        var topicSet = new HashSet<string>(subscribedTopics, StringComparer.Ordinal);
        foreach (var (name, candidate) in _clients)
        {
            if (!candidate.Subscriber)
            {
                continue;
            }

            if (topicSet.Count == 0 && candidate.SubUnfiltered)
            {
                return name;
            }

            if (topicSet.Count > 0 &&
                !candidate.SubUnfiltered &&
                candidate.SubTopics is not null &&
                topicSet.SetEquals(candidate.SubTopics))
            {
                return name;
            }
        }

        return resolved;
    }

    private static Dictionary<string, object?>? FormatCheckpoint(Checkpoint? checkpoint)
    {
        if (checkpoint?.LastDocumentId is null || checkpoint.UpdatedAt is null)
        {
            return null;
        }

        return new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["lastDocumentId"] = checkpoint.LastDocumentId.Value.ToString("D"),
            ["updatedAt"] = FormatTimestamp(checkpoint.UpdatedAt.Value),
        };
    }

    private static string FormatTimestamp(DateTimeOffset timestamp)
    {
        return timestamp.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffffffZ", CultureInfo.InvariantCulture);
    }

    private sealed class AllListenersObserver(TlaTraceRecorder recorder) : IObserver<DiagnosticListener>
    {
        public void OnCompleted()
        {
        }

        public void OnError(Exception error)
        {
        }

        public void OnNext(DiagnosticListener value)
        {
            recorder.AttachToListener(value);
        }
    }

    private sealed class EventObserver(TlaTraceRecorder recorder) : IObserver<KeyValuePair<string, object?>>
    {
        public void OnCompleted()
        {
        }

        public void OnError(Exception error)
        {
        }

        public void OnNext(KeyValuePair<string, object?> value)
        {
            recorder.OnEvent(value);
        }
    }
}

internal static class TlaTraceValidatorRunner
{
    private static readonly SemaphoreSlim BuildLock = new(1, 1);

    public static async Task ValidateTraceAsync(
        string ndjsonPath,
        string? expectFailure = null,
        CancellationToken cancellationToken = default)
    {
        var repoRoot = FindRepoRoot();
        var specDir = Path.Combine(repoRoot, "formal", "replication-protocol");

        // Optionally export valid recorded traces when RXDB_TRACE_OUTPUT_DIR is configured by CI.
        var exportDir = Environment.GetEnvironmentVariable("RXDB_TRACE_OUTPUT_DIR");
        if (expectFailure is null && !string.IsNullOrWhiteSpace(exportDir))
        {
            Directory.CreateDirectory(exportDir);
            File.Copy(ndjsonPath, Path.Combine(exportDir, Path.GetFileName(ndjsonPath)), overwrite: true);
        }

        var verifierBin = await ResolveVerifierBinaryAsync(repoRoot, cancellationToken);
        var tlaJar = TryResolveCachedTlaJar();
        var hasJava = HasExecutableOnPath("java");
        var requireTlc = string.Equals(
            Environment.GetEnvironmentVariable("RXDB_REQUIRE_TLC_TRACE_VALIDATION"),
            "1",
            StringComparison.Ordinal);

        if (expectFailure is null)
        {
            // Always verify schema and deterministic TraceData.tla translation via Lean rxdb-verify.
            var translateResult = await RunProcessAsync(
                verifierBin,
                ["tla-trace", "--translate-only", "--spec-dir", specDir, ndjsonPath],
                repoRoot,
                cancellationToken);
            translateResult.ExitCode.Should().Be(
                0,
                $"NDJSON-to-TLA+ translation failed for {ndjsonPath}:\nSTDOUT:\n{translateResult.StdOut}\nSTDERR:\n{translateResult.StdErr}");
        }

        if (!hasJava || tlaJar is null)
        {
            if (requireTlc)
            {
                throw new InvalidOperationException(
                    $"RXDB_REQUIRE_TLC_TRACE_VALIDATION=1 requires both java on PATH and cached tla2tools-v1.7.4.jar (hasJava={hasJava}, tlaJar={tlaJar ?? "<missing>"}).");
            }

            return;
        }

        var args = new List<string> { "tla-trace", "--spec-dir", specDir, "--tla-jar", tlaJar };
        if (!string.IsNullOrWhiteSpace(expectFailure))
        {
            args.Add("--expect-failure");
            args.Add(expectFailure);
        }

        args.Add(ndjsonPath);

        var tlcResult = await RunProcessAsync(verifierBin, args, repoRoot, cancellationToken);
        tlcResult.ExitCode.Should().Be(
            0,
            $"TLC trace validation failed for {ndjsonPath} (expectFailure={expectFailure ?? "PASS"}):\nSTDOUT:\n{tlcResult.StdOut}\nSTDERR:\n{tlcResult.StdErr}");
    }

    internal static string FindRepoRoot()
    {
        var current = new DirectoryInfo(AppContext.BaseDirectory);
        while (current is not null)
        {
            var lakefile = Path.Combine(current.FullName, "tools", "rxdb-verify", "lakefile.toml");
            var traceSpec = Path.Combine(current.FullName, "formal", "replication-protocol", "TraceValidation.tla");
            if (File.Exists(lakefile) && File.Exists(traceSpec))
            {
                return current.FullName;
            }

            current = current.Parent;
        }

        throw new InvalidOperationException(
            "Unable to locate repository root containing tools/rxdb-verify/lakefile.toml and formal/replication-protocol/TraceValidation.tla.");
    }

    internal static async Task<string> ResolveVerifierBinaryAsync(string repoRoot, CancellationToken cancellationToken)
    {
        var explicitBin = Environment.GetEnvironmentVariable("RXDB_VERIFY_BIN");
        if (!string.IsNullOrWhiteSpace(explicitBin))
        {
            if (!File.Exists(explicitBin))
            {
                throw new InvalidOperationException($"RXDB_VERIFY_BIN points to a missing binary: '{explicitBin}'.");
            }

            return explicitBin;
        }

        var verifyDir = Path.Combine(repoRoot, "tools", "rxdb-verify");
        var binName = OperatingSystem.IsWindows() ? "rxdb-verify.exe" : "rxdb-verify";
        var binPath = Path.Combine(verifyDir, ".lake", "build", "bin", binName);
        if (File.Exists(binPath))
        {
            return binPath;
        }

        await BuildLock.WaitAsync(cancellationToken);
        try
        {
            if (File.Exists(binPath))
            {
                return binPath;
            }

            var lakeBin = TryResolveLakeExecutable();
            if (lakeBin is null)
            {
                throw new InvalidOperationException(
                    $"rxdb-verify binary not found at '{binPath}' and 'lake' is not on PATH. " +
                    "Install Lean 4 (tools/rxdb-verify/lean-toolchain) and run '(cd tools/rxdb-verify && lake build --wfail rxdb-verify)' or set RXDB_VERIFY_BIN.");
            }

            var buildResult = await RunProcessAsync(
                lakeBin,
                ["build", "--wfail", "rxdb-verify"],
                verifyDir,
                cancellationToken);
            if (buildResult.ExitCode != 0 || !File.Exists(binPath))
            {
                throw new InvalidOperationException(
                    $"Failed to build rxdb-verify (exit {buildResult.ExitCode}):\nSTDOUT:\n{buildResult.StdOut}\nSTDERR:\n{buildResult.StdErr}");
            }

            return binPath;
        }
        finally
        {
            BuildLock.Release();
        }
    }

    private static string? TryResolveLakeExecutable()
    {
        if (HasExecutableOnPath("lake"))
        {
            return "lake";
        }

        var userProfile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        if (!string.IsNullOrEmpty(userProfile))
        {
            var elanLake = Path.Combine(userProfile, ".elan", "bin", OperatingSystem.IsWindows() ? "lake.exe" : "lake");
            if (File.Exists(elanLake))
            {
                return elanLake;
            }
        }

        if (File.Exists("/opt/homebrew/bin/lake"))
        {
            return "/opt/homebrew/bin/lake";
        }

        if (File.Exists("/usr/local/bin/lake"))
        {
            return "/usr/local/bin/lake";
        }

        return null;
    }

    internal static string? TryResolveCachedTlaJar()
    {
        return ResolveCachedTlaJarPath(
            Environment.GetEnvironmentVariable("TLA2TOOLS_CACHE"),
            Environment.GetEnvironmentVariable("XDG_CACHE_HOME"),
            Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
            File.Exists);
    }

    internal static string? ResolveCachedTlaJarPath(
        string? explicitCache,
        string? xdgCache,
        string? userProfile,
        Func<string, bool> fileExists)
    {
        if (!string.IsNullOrEmpty(explicitCache))
        {
            return fileExists(explicitCache) ? explicitCache : null;
        }

        if (!string.IsNullOrEmpty(xdgCache))
        {
            var xdgJar = Path.Combine(xdgCache, "rxdbdotnet", "tla2tools-v1.7.4.jar");
            return fileExists(xdgJar) ? xdgJar : null;
        }

        if (!string.IsNullOrEmpty(userProfile))
        {
            var homeJar = Path.Combine(userProfile, ".cache", "rxdbdotnet", "tla2tools-v1.7.4.jar");
            return fileExists(homeJar) ? homeJar : null;
        }

        return null;
    }

    internal static bool HasExecutableOnPath(string name)
    {
        var pathEnv = Environment.GetEnvironmentVariable("PATH");
        if (string.IsNullOrWhiteSpace(pathEnv))
        {
            return false;
        }

        foreach (var dir in pathEnv.Split(Path.PathSeparator, StringSplitOptions.RemoveEmptyEntries))
        {
            var candidate = Path.Combine(dir, name);
            if (File.Exists(candidate))
            {
                return true;
            }

            if (OperatingSystem.IsWindows() && File.Exists(candidate + ".exe"))
            {
                return true;
            }
        }

        return false;
    }

    internal static async Task<(int ExitCode, string StdOut, string StdErr)> RunProcessAsync(
        string fileName,
        IReadOnlyList<string> arguments,
        string workingDirectory,
        CancellationToken cancellationToken,
        IReadOnlyDictionary<string, string?>? environmentOverrides = null)
    {
        var startInfo = new ProcessStartInfo
        {
            FileName = fileName,
            WorkingDirectory = workingDirectory,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
            CreateNoWindow = true,
        };

        if (environmentOverrides is not null)
        {
            foreach (var (key, value) in environmentOverrides)
            {
                if (value is null)
                {
                    startInfo.Environment.Remove(key);
                }
                else
                {
                    startInfo.Environment[key] = value;
                }
            }
        }

        foreach (var arg in arguments)
        {
            startInfo.ArgumentList.Add(arg);
        }

        using var process = Process.Start(startInfo)
                            ?? throw new InvalidOperationException($"Failed to start process '{fileName}'.");
        var stdoutTask = process.StandardOutput.ReadToEndAsync(cancellationToken);
        var stderrTask = process.StandardError.ReadToEndAsync(cancellationToken);
        await process.WaitForExitAsync(cancellationToken);
        return (process.ExitCode, await stdoutTask, await stderrTask);
    }
}
