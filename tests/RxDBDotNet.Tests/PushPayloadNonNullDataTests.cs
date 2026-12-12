using System;
using System.Collections.Generic;
using System.Linq;
using System.Security.Authentication;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using FluentAssertions;
using HotChocolate;
using HotChocolate.Execution;
using HotChocolate.Types;
using Microsoft.Extensions.DependencyInjection;
using RxDBDotNet.Documents;
using RxDBDotNet.Extensions;
using RxDBDotNet.Services;
using RxDBDotNet.Tests.Model;

namespace RxDBDotNet.Tests;

public sealed class PushPayloadNonNullDataTests
{
    [Fact]
    public async Task PushMutation_WhenUnauthorizedAccessExceptionThrown_ShouldReturnEmptyArrayAndError()
    {
        // Arrange
        var service = new InMemoryItemDocumentService
        {
            OnCreate = _ => throw new UnauthorizedAccessException("Forbidden write"),
        };

        var executor = await BuildExecutorAsync(service);

        // Act
        using var json = await ExecutePushItemMutationAsync(executor, Guid.NewGuid());

        // Assert
        var payload = json.RootElement.GetProperty("data").GetProperty("pushItem");
        var documents = payload.GetProperty("item");
        documents.ValueKind.Should().Be(JsonValueKind.Array, "the RxDB push protocol requires a non-null array on mapped errors");
        documents.GetArrayLength().Should().Be(0);

        var errors = payload.GetProperty("errors");
        errors.ValueKind.Should().Be(JsonValueKind.Array);
        errors.GetArrayLength().Should().Be(1);
        errors[0].GetProperty("__typename").GetString().Should().Be("UnauthorizedAccessError");
    }

    [Fact]
    public async Task PushMutation_WhenAuthenticationExceptionThrown_ShouldReturnEmptyArrayAndError()
    {
        // Arrange
        var service = new InMemoryItemDocumentService
        {
            OnCreate = _ => throw new AuthenticationException("Unauthenticated write"),
        };

        var executor = await BuildExecutorAsync(service);

        // Act
        using var json = await ExecutePushItemMutationAsync(executor, Guid.NewGuid());

        // Assert
        var payload = json.RootElement.GetProperty("data").GetProperty("pushItem");
        var documents = payload.GetProperty("item");
        documents.ValueKind.Should().Be(JsonValueKind.Array);
        documents.GetArrayLength().Should().Be(0);

        var errors = payload.GetProperty("errors");
        errors.GetArrayLength().Should().Be(1);
        errors[0].GetProperty("__typename").GetString().Should().Be("AuthenticationError");
    }

    [Fact]
    public async Task PushMutation_WhenCustomFieldErrorThrown_ShouldReturnEmptyArrayAndError()
    {
        // Arrange
        var service = new InMemoryItemDocumentService
        {
            OnCreate = _ => throw new CustomTestException("Custom validation error", "detail-1"),
        };

        var executor = await BuildExecutorAsync(service);

        // Act
        using var json = await ExecutePushItemMutationAsync(executor, Guid.NewGuid());

        // Assert
        var payload = json.RootElement.GetProperty("data").GetProperty("pushItem");
        var documents = payload.GetProperty("item");
        documents.ValueKind.Should().Be(JsonValueKind.Array);
        documents.GetArrayLength().Should().Be(0);

        var errors = payload.GetProperty("errors");
        errors.GetArrayLength().Should().Be(1);
        errors[0].GetProperty("__typename").GetString().Should().Be("CustomTestError");
        errors[0].GetProperty("message").GetString().Should().Be("Custom validation error");
    }

    [Fact]
    public async Task PushMutation_WhenConflictDetected_ShouldPreserveConflictingDocuments()
    {
        // Arrange
        var existingId = Guid.NewGuid();
        var existing = new PushTestItem
        {
            Id = existingId,
            Title = "Server version",
            UpdatedAt = new DateTimeOffset(2026, 4, 1, 10, 0, 0, TimeSpan.Zero),
            IsDeleted = false,
            Topics = [],
        };
        var service = new InMemoryItemDocumentService([existing]);
        var executor = await BuildExecutorAsync(service);

        // Act: push with assumedMasterState = null while server already has existingId -> conflict
        using var json = await ExecutePushItemMutationAsync(executor, existingId);

        // Assert
        var payload = json.RootElement.GetProperty("data").GetProperty("pushItem");
        var documents = payload.GetProperty("item");
        documents.ValueKind.Should().Be(JsonValueKind.Array);
        documents.GetArrayLength().Should().Be(1);
        documents[0].GetProperty("id").GetGuid().Should().Be(existingId);
        documents[0].GetProperty("title").GetString().Should().Be("Server version");
        payload.GetProperty("errors").ValueKind.Should().Be(JsonValueKind.Null);
    }

    [Fact]
    public async Task PushMutation_WithMultipleReplicatedDocuments_ShouldKeepEveryPayloadNonNullOnError()
    {
        // Arrange
        var itemService = new InMemoryItemDocumentService
        {
            OnCreate = _ => throw new UnauthorizedAccessException("Item write denied"),
        };
        var noteService = new InMemoryNoteDocumentService
        {
            OnCreate = _ => throw new UnauthorizedAccessException("Note write denied"),
        };

        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<PushTestItem>>(itemService);
        services.AddSingleton<IDocumentService<PushTestNote>>(noteService);
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<PushTestItem>()
            .AddReplicatedDocument<PushTestNote>()
            .AddInMemorySubscriptions();

        var executor = await services.BuildServiceProvider().GetRequestExecutorAsync();

        // Act
        using var itemJson = await ExecutePushItemMutationAsync(executor, Guid.NewGuid());
        using var noteJson = await ExecutePushNoteMutationAsync(executor, Guid.NewGuid());

        // Assert
        var itemDocs = itemJson.RootElement.GetProperty("data").GetProperty("pushItem").GetProperty("item");
        itemDocs.ValueKind.Should().Be(JsonValueKind.Array);
        itemDocs.GetArrayLength().Should().Be(0);

        var noteDocs = noteJson.RootElement.GetProperty("data").GetProperty("pushNote").GetProperty("note");
        noteDocs.ValueKind.Should().Be(JsonValueKind.Array);
        noteDocs.GetArrayLength().Should().Be(0);
    }

    [Fact]
    public async Task UnrelatedPushMutation_WhenMappedErrorThrown_ShouldKeepNullPayloadField()
    {
        // Arrange: register both a replicated document and an unrelated mutation whose payload also
        // matches the Push{Name}Payload convention but returns a single object rather than a list.
        var itemService = new InMemoryItemDocumentService();
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<PushTestItem>>(itemService);
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<PushTestItem>()
            .AddTypeExtension(new ObjectTypeExtension(descriptor =>
            {
                descriptor.Name("Mutation")
                    .Field("pushOrder")
                    .UseMutationConvention()
                    .Type<ObjectType<Order>>()
                    .Argument("orderId", a => a.Type<NonNullType<StringType>>())
                    .Error<InvalidOperationException>()
                    .Resolve(context =>
                    {
                        var orderId = context.ArgumentValue<string>("orderId");
                        throw new InvalidOperationException($"Order {orderId} failed");
                    });
            }))
            .AddInMemorySubscriptions();

        var executor = await services.BuildServiceProvider().GetRequestExecutorAsync();

        const string mutation = """
            mutation {
              pushOrder(input: { orderId: "ord-1" }) {
                order {
                  id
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

        // Act
        var result = await executor.ExecuteAsync(mutation);
        using var json = JsonDocument.Parse(result.ToJson());

        // Assert: top-level GraphQL errors must be absent (no runtime type-mismatch crash),
        // and the unrelated non-replicated mutation payload keeps its standard null data field.
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());
        var payload = json.RootElement.GetProperty("data").GetProperty("pushOrder");
        payload.GetProperty("order").ValueKind.Should().Be(JsonValueKind.Null);
        payload.GetProperty("errors").GetArrayLength().Should().Be(1);
    }

    [Fact]
    public async Task PushMutation_WithAcronymGraphQLName_ShouldReturnEmptyArrayOnMappedError()
    {
        // Arrange: verifies the interceptor resolves the camelCase/acronym payload field name (URLItem -> urlItem).
        var service = new InMemoryUrlItemDocumentService
        {
            OnCreate = _ => throw new UnauthorizedAccessException("Denied"),
        };

        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<PushUrlItem>>(service);
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<PushUrlItem>()
            .AddInMemorySubscriptions();

        var executor = await services.BuildServiceProvider().GetRequestExecutorAsync();

        const string mutation = """
            mutation PushURLItem($input: PushURLItemInput!) {
              pushURLItem(input: $input) {
                urlItem {
                  id
                }
                errors {
                  __typename
                }
              }
            }
            """;

        var variables = new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["input"] = new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["uRLItemPushRow"] = new List<object?>
                {
                    new Dictionary<string, object?>(StringComparer.Ordinal)
                    {
                        ["assumedMasterState"] = null,
                        ["newDocumentState"] = new Dictionary<string, object?>(StringComparer.Ordinal)
                        {
                            ["id"] = Guid.NewGuid(),
                            ["updatedAt"] = "2026-04-01T10:00:00.000Z",
                            ["isDeleted"] = false,
                            ["topics"] = Array.Empty<string>(),
                        },
                    },
                },
            },
        };

        var request = QueryRequestBuilder.New()
            .SetQuery(mutation)
            .SetVariableValues(variables)
            .Create();

        // Act
        var result = await executor.ExecuteAsync(request);
        using var json = JsonDocument.Parse(result.ToJson());

        // Assert
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());
        var payload = json.RootElement.GetProperty("data").GetProperty("pushURLItem");
        var documents = payload.GetProperty("urlItem");
        documents.ValueKind.Should().Be(JsonValueKind.Array);
        documents.GetArrayLength().Should().Be(0);
        payload.GetProperty("errors").GetArrayLength().Should().Be(1);
    }

    private static async Task<IRequestExecutor> BuildExecutorAsync(InMemoryItemDocumentService service)
    {
        var services = new ServiceCollection();
        services.AddSingleton<IDocumentService<PushTestItem>>(service);
        services.AddGraphQLServer()
            .AddMutationConventions()
            .AddReplication()
            .AddReplicatedDocument<PushTestItem>(options => options.Errors.Add(typeof(CustomTestException)))
            .AddInMemorySubscriptions();

        return await services.BuildServiceProvider().GetRequestExecutorAsync();
    }

    private static async Task<JsonDocument> ExecutePushItemMutationAsync(IRequestExecutor executor, Guid id)
    {
        const string mutation = """
            mutation PushItem($input: PushItemInput!) {
              pushItem(input: $input) {
                item {
                  id
                  title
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

        var variables = new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["input"] = new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["itemPushRow"] = new List<object?>
                {
                    new Dictionary<string, object?>(StringComparer.Ordinal)
                    {
                        ["assumedMasterState"] = null,
                        ["newDocumentState"] = new Dictionary<string, object?>(StringComparer.Ordinal)
                        {
                            ["id"] = id,
                            ["title"] = "Client title",
                            ["updatedAt"] = "2026-04-01T10:00:00.000Z",
                            ["isDeleted"] = false,
                            ["topics"] = Array.Empty<string>(),
                        },
                    },
                },
            },
        };

        var request = QueryRequestBuilder.New()
            .SetQuery(mutation)
            .SetVariableValues(variables)
            .Create();

        var result = await executor.ExecuteAsync(request);
        var json = JsonDocument.Parse(result.ToJson());
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());
        return json;
    }

    private static async Task<JsonDocument> ExecutePushNoteMutationAsync(IRequestExecutor executor, Guid id)
    {
        const string mutation = """
            mutation PushNote($input: PushNoteInput!) {
              pushNote(input: $input) {
                note {
                  id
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

        var variables = new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["input"] = new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["notePushRow"] = new List<object?>
                {
                    new Dictionary<string, object?>(StringComparer.Ordinal)
                    {
                        ["assumedMasterState"] = null,
                        ["newDocumentState"] = new Dictionary<string, object?>(StringComparer.Ordinal)
                        {
                            ["id"] = id,
                            ["updatedAt"] = "2026-04-01T10:00:00.000Z",
                            ["isDeleted"] = false,
                            ["topics"] = Array.Empty<string>(),
                        },
                    },
                },
            },
        };

        var request = QueryRequestBuilder.New()
            .SetQuery(mutation)
            .SetVariableValues(variables)
            .Create();

        var result = await executor.ExecuteAsync(request);
        var json = JsonDocument.Parse(result.ToJson());
        json.RootElement.TryGetProperty("errors", out _).Should().BeFalse(json.RootElement.GetRawText());
        return json;
    }

    [GraphQLName("Item")]
    private sealed class PushTestItem : IReplicatedDocument
    {
        public required Guid Id { get; init; }

        public required string Title { get; set; }

        public required DateTimeOffset UpdatedAt { get; set; }

        public required bool IsDeleted { get; set; }

        public List<string>? Topics { get; init; }
    }

    [GraphQLName("Note")]
    private sealed class PushTestNote : IReplicatedDocument
    {
        public required Guid Id { get; init; }

        public required DateTimeOffset UpdatedAt { get; set; }

        public required bool IsDeleted { get; set; }

        public List<string>? Topics { get; init; }
    }

    private sealed class Order
    {
        public required string Id { get; init; }
    }

    [GraphQLName("URLItem")]
    private sealed class PushUrlItem : IReplicatedDocument
    {
        public required Guid Id { get; init; }

        public required DateTimeOffset UpdatedAt { get; set; }

        public required bool IsDeleted { get; set; }

        public List<string>? Topics { get; init; }
    }

    private sealed class InMemoryUrlItemDocumentService : IDocumentService<PushUrlItem>
    {
        private readonly Dictionary<Guid, PushUrlItem> _documents = [];

        public Action<PushUrlItem>? OnCreate { get; init; }

        public IQueryable<PushUrlItem> GetQueryableDocuments() => _documents.Values.AsQueryable();

        public Task<List<PushUrlItem>> ExecuteQueryAsync(IQueryable<PushUrlItem> query, CancellationToken cancellationToken) =>
            Task.FromResult(query.ToList());

        public Task<PushUrlItem?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken) =>
            Task.FromResult(_documents.GetValueOrDefault(id));

        public Task<PushUrlItem> CreateDocumentAsync(PushUrlItem document, CancellationToken cancellationToken)
        {
            OnCreate?.Invoke(document);
            _documents[document.Id] = document;
            return Task.FromResult(document);
        }

        public Task<PushUrlItem> UpdateDocumentAsync(PushUrlItem document, CancellationToken cancellationToken)
        {
            _documents[document.Id] = document;
            return Task.FromResult(document);
        }

        public Task<PushUrlItem> MarkAsDeletedAsync(PushUrlItem document, CancellationToken cancellationToken)
        {
            document.IsDeleted = true;
            _documents[document.Id] = document;
            return Task.FromResult(document);
        }

        public bool AreDocumentsEqual(PushUrlItem document1, PushUrlItem document2) =>
            document1.Id == document2.Id
            && document1.UpdatedAt == document2.UpdatedAt
            && document1.IsDeleted == document2.IsDeleted;

        public Task SaveChangesAsync(CancellationToken cancellationToken) => Task.CompletedTask;
    }

    private sealed class InMemoryItemDocumentService : IDocumentService<PushTestItem>
    {
        private readonly Dictionary<Guid, PushTestItem> _documents;

        public InMemoryItemDocumentService(IEnumerable<PushTestItem>? seed = null)
        {
            _documents = seed?.ToDictionary(d => d.Id) ?? [];
        }

        public Action<PushTestItem>? OnCreate { get; init; }

        public IQueryable<PushTestItem> GetQueryableDocuments() => _documents.Values.AsQueryable();

        public Task<List<PushTestItem>> ExecuteQueryAsync(IQueryable<PushTestItem> query, CancellationToken cancellationToken) =>
            Task.FromResult(query.ToList());

        public Task<PushTestItem?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken) =>
            Task.FromResult(_documents.GetValueOrDefault(id));

        public Task<PushTestItem> CreateDocumentAsync(PushTestItem document, CancellationToken cancellationToken)
        {
            OnCreate?.Invoke(document);
            _documents[document.Id] = document;
            return Task.FromResult(document);
        }

        public Task<PushTestItem> UpdateDocumentAsync(PushTestItem document, CancellationToken cancellationToken)
        {
            _documents[document.Id] = document;
            return Task.FromResult(document);
        }

        public Task<PushTestItem> MarkAsDeletedAsync(PushTestItem document, CancellationToken cancellationToken)
        {
            document.IsDeleted = true;
            _documents[document.Id] = document;
            return Task.FromResult(document);
        }

        public bool AreDocumentsEqual(PushTestItem document1, PushTestItem document2) =>
            document1.Id == document2.Id
            && string.Equals(document1.Title, document2.Title, StringComparison.Ordinal)
            && document1.UpdatedAt == document2.UpdatedAt
            && document1.IsDeleted == document2.IsDeleted;

        public Task SaveChangesAsync(CancellationToken cancellationToken) => Task.CompletedTask;
    }

    private sealed class InMemoryNoteDocumentService : IDocumentService<PushTestNote>
    {
        private readonly Dictionary<Guid, PushTestNote> _documents = [];

        public Action<PushTestNote>? OnCreate { get; init; }

        public IQueryable<PushTestNote> GetQueryableDocuments() => _documents.Values.AsQueryable();

        public Task<List<PushTestNote>> ExecuteQueryAsync(IQueryable<PushTestNote> query, CancellationToken cancellationToken) =>
            Task.FromResult(query.ToList());

        public Task<PushTestNote?> GetDocumentByIdAsync(Guid id, CancellationToken cancellationToken) =>
            Task.FromResult(_documents.GetValueOrDefault(id));

        public Task<PushTestNote> CreateDocumentAsync(PushTestNote document, CancellationToken cancellationToken)
        {
            OnCreate?.Invoke(document);
            _documents[document.Id] = document;
            return Task.FromResult(document);
        }

        public Task<PushTestNote> UpdateDocumentAsync(PushTestNote document, CancellationToken cancellationToken)
        {
            _documents[document.Id] = document;
            return Task.FromResult(document);
        }

        public Task<PushTestNote> MarkAsDeletedAsync(PushTestNote document, CancellationToken cancellationToken)
        {
            document.IsDeleted = true;
            _documents[document.Id] = document;
            return Task.FromResult(document);
        }

        public bool AreDocumentsEqual(PushTestNote document1, PushTestNote document2) =>
            document1.Id == document2.Id
            && document1.UpdatedAt == document2.UpdatedAt
            && document1.IsDeleted == document2.IsDeleted;

        public Task SaveChangesAsync(CancellationToken cancellationToken) => Task.CompletedTask;
    }
}
