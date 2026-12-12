# Authentication and Subscriptions

This guide covers HTTP and WebSocket authentication, multi-scheme JWT/OIDC validation, topic-based event fanout, and custom `SubscriptionResolver<TDocument>` subclasses.

## HTTP Authentication (Pull Queries & Push Mutations)

Pull queries (`pull{Document}`) and push mutations (`push{Document}`) run over standard ASP.NET Core HTTP pipelines:

1. Configure ASP.NET Core authentication (`AddAuthentication` / `AddJwtBearer`) and authorization policies (`AddAuthorization` / `AddAuthorizationBuilder`).
2. Install `HotChocolate.AspNetCore.Authorization` (`13.x`, matching your Hot Chocolate version) and call `.AddAuthorization()` on `IRequestExecutorBuilder` (`builder.Services.AddGraphQLServer().AddAuthorization()`).
3. Ensure `app.UseAuthentication()` and `app.UseAuthorization()` run before `app.MapGraphQL()`.

## WebSocket Subscription Authentication (`graphql-transport-ws`)

GraphQL subscriptions run over WebSockets, where browsers cannot attach arbitrary HTTP `Authorization` headers during the upgrade handshake. `AddReplication()` automatically registers `SubscriptionJwtAuthInterceptor` (a Hot Chocolate `DefaultSocketSessionInterceptor`) to authenticate the `graphql-transport-ws` `ConnectionInit` payload.

### Default Single-Scheme Setup

By default, `SubscriptionJwtAuthInterceptor` validates tokens against `JwtBearerDefaults.AuthenticationScheme` (`"Bearer"`), reusing the exact `JwtBearerOptions` configured in `AddJwtBearer(...)`:

```csharp
builder.Services
    .AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.Audience = "your-api";
        options.TokenValidationParameters = validationParameters;
    });

builder.Services
    .AddGraphQLServer()
    .AddAuthorization()
    .AddMutationConventions()
    .AddReplication()
    .AddReplicatedDocument<Workspace>();
```

### Multiple Authentication Schemes

When clients authenticate with tokens from more than one issuer or scheme, register each `JwtBearer` scheme in ASP.NET Core and add its name to `ReplicationOptions.Security`:

```csharp
builder.Services
    .AddAuthentication()
    .AddJwtBearer("Bearer", options =>
    {
        options.Audience = "default-api";
        options.TokenValidationParameters = defaultValidationParameters;
    })
    .AddJwtBearer("PartnerJwt", options =>
    {
        options.Audience = "partner-api";
        options.TokenValidationParameters = partnerValidationParameters;
    });

builder.Services
    .AddGraphQLServer()
    .AddAuthorization()
    .AddMutationConventions()
    .AddReplication(options =>
    {
        // "Bearer" is included by default; additional schemes are tried in registration order.
        options.Security.TryAddSubscriptionAuthenticationScheme("PartnerJwt");
    })
    .AddReplicatedDocument<Workspace>();
```

### OIDC Dynamic Key Rotation

`SubscriptionJwtAuthInterceptor` inspects `JwtBearerOptions.ConfigurationManager` when configured with an OIDC `Authority`. Before validating a token, it fetches the latest OpenID Connect metadata and refreshes `IssuerSigningKeys` (and `ValidIssuer` when `ValidateIssuer` is enabled), supporting identity-provider key rotation without restarting the server:

```csharp
builder.Services
    .AddAuthentication()
    .AddJwtBearer("OidcScheme", options =>
    {
        options.Authority = "https://idp.example.com";
        options.Audience = "your-api";
        options.RequireHttpsMetadata = true;
    });

builder.Services
    .AddGraphQLServer()
    .AddAuthorization()
    .AddMutationConventions()
    .AddReplication(options =>
    {
        options.Security.TryAddSubscriptionAuthenticationScheme("OidcScheme");
    });
```

### Connection Validation Behavior

When a WebSocket client sends `ConnectionInit`:

1. `SubscriptionJwtAuthInterceptor` checks `IAuthenticationSchemeProvider` for the schemes listed in `ReplicationOptions.Security.SubscriptionAuthenticationSchemes`.
   - If **no** configured scheme exists in ASP.NET Core authentication, the connection is accepted unauthenticated (supporting unauthenticated local development or public collections).
   - If any error occurs while inspecting schemes, the connection is rejected fail-closed.
2. When at least one configured scheme is registered, the interceptor extracts the `Bearer <token>` header from `connectionParams.headers.Authorization`.
3. It tries each configured scheme in order and accepts the socket on the first valid token, attaching the resulting `ClaimsPrincipal` to `session.Connection.HttpContext.User`.
4. If the token is missing, malformed, rejected by every scheme, or throws during validation, the WebSocket closes with `4403: Forbidden` and a diagnostic `reason`.

### Client WebSocket Configuration

Pass the bearer token in `connectionParams.headers.Authorization` using `graphql-ws` (or RxDB's `includeWsHeaders: true` with `headers: { Authorization: 'Bearer ...' }`):

```typescript
import { createClient } from 'graphql-ws';

const client = createClient({
  url: 'wss://api.example.com/graphql',
  connectionParams: {
    headers: {
      Authorization: `Bearer ${jwtToken}`,
    },
  },
});
```

> **About the `headers` argument on `stream{Document}`:** The GraphQL subscription field accepts an optional `headers: {Document}InputHeaders` argument for RxDB GraphQL plugin schema compatibility, but `SubscriptionJwtAuthInterceptor` always authenticates from the WebSocket `ConnectionInit` payload rather than the field argument.

## Subscription Topic Filtering

`DefaultEventPublisher` publishes each changed document as a single-document `DocumentPullBulk<TDocument>` message onto the Hot Chocolate topic `Stream_{typeof(TDocument).Name}`:

```csharp
var document = new LiveDoc
{
    Id = Guid.NewGuid(),
    Content = "Updated content",
    UpdatedAt = DateTimeOffset.UtcNow,
    IsDeleted = false,
    Topics = [$"workspace-{workspaceId}"],
};
```

When a client subscribes to `streamLiveDoc(topics: ["workspace-..."])`:

- If `topics` is `null` or empty, the default `SubscriptionResolver<TDocument>` yields all events on `Stream_{typeof(TDocument).Name}` unchanged.
- If `topics` is non-empty, the default `SubscriptionResolver<TDocument>` filters `Documents` per document (`StringComparer.Ordinal`) and yields a new `DocumentPullBulk<TDocument>` containing only matching documents (preserving `Checkpoint` without mutating the shared broadcast bulk), skipping non-empty bulks with zero matching documents.
- Empty bulks (`Documents.Count == 0`) are always yielded unchanged to preserve checkpoint continuity.

> **Security note:** Client-supplied `topics` are a delivery filter, not a tenant isolation boundary on their own. Enforce tenant or row-level authorization in a custom `SubscriptionResolver<TDocument>` subclass so callers cannot subscribe to another tenant's topics.

## Custom Subscription Resolvers

In `v2.0.0`, `SubscriptionResolver<TDocument>` is non-sealed and exposes a `virtual` `DocumentChangedStream` method receiving the active Hot Chocolate `IResolverContext`:

```csharp
public virtual IAsyncEnumerable<DocumentPullBulk<TDocument>> DocumentChangedStream(
    ITopicEventReceiver eventReceiver,
    List<string>? topics,
    IResolverContext context,
    CancellationToken cancellationToken)
```

Use `AddReplicatedDocument<TDocument, TSubscriptionResolver>()` to plug in per-connection authorization, tenant isolation, feature gating, or subscriber-specific document projection.

### Example: Tenant-Scoped Subscription Resolver

```csharp
using System.Runtime.CompilerServices;
using HotChocolate;
using HotChocolate.Resolvers;
using HotChocolate.Subscriptions;
using RxDBDotNet.Models;
using RxDBDotNet.Resolvers;

public sealed class TenantWorkspaceSubscriptionResolver : SubscriptionResolver<Workspace>
{
    public override IAsyncEnumerable<DocumentPullBulk<Workspace>> DocumentChangedStream(
        ITopicEventReceiver eventReceiver,
        List<string>? topics,
        IResolverContext context,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(eventReceiver);
        ArgumentNullException.ThrowIfNull(context);

        var tenantId = context.GetUser()?.FindFirst("tenant_id")?.Value;
        if (string.IsNullOrWhiteSpace(tenantId))
        {
            throw new UnauthorizedAccessException("Missing tenant_id claim.");
        }

        // Delegate base topic subscription and enforce server-side tenant filtering per event
        return FilterByTenantAsync(
            base.DocumentChangedStream(eventReceiver, topics, context, cancellationToken),
            tenantId,
            cancellationToken);
    }

    private static async IAsyncEnumerable<DocumentPullBulk<Workspace>> FilterByTenantAsync(
        IAsyncEnumerable<DocumentPullBulk<Workspace>> source,
        string allowedTenantId,
        [EnumeratorCancellation] CancellationToken cancellationToken)
    {
        await foreach (var bulk in source.WithCancellation(cancellationToken))
        {
            var visibleDocs = bulk.Documents
                .Where(d => string.Equals(d.TenantId, allowedTenantId, StringComparison.Ordinal))
                .ToList();

            if (visibleDocs.Count > 0)
            {
                yield return new DocumentPullBulk<Workspace>
                {
                    Documents = visibleDocs,
                    Checkpoint = bulk.Checkpoint,
                };
            }
        }
    }
}
```

Register the custom resolver when adding the document:

```csharp
builder.Services
    .AddGraphQLServer()
    .AddAuthorization()
    .AddMutationConventions()
    .AddReplication()
    .AddReplicatedDocument<Workspace, TenantWorkspaceSubscriptionResolver>(options =>
    {
        options.Security.RequirePolicyToRead("CanReadWorkspace");
    })
    .AddRedisSubscriptions(sp => sp.GetRequiredService<IConnectionMultiplexer>());
```

### Important Resolver Rules

- **No constructor injection**: Following Hot Chocolate `13.x` resolver conventions, do not inject services through the `SubscriptionResolver<TDocument>` constructor. Resolve DI services dynamically via `context.Services.GetRequiredService<T>()` inside `DocumentChangedStream`.
- **Single-document events**: When projecting or filtering multi-document bulks in custom `IEventPublisher` implementations, construct a new `DocumentPullBulk<TDocument>` containing only the documents authorized for that subscriber rather than yielding the unfiltered bulk.
- **Scale-out backplane**: Use `AddRedisSubscriptions(...)` (from `HotChocolate.Subscriptions.Redis` `13.x`) in multi-instance deployments so mutations committed on one node stream reliably to WebSocket subscribers connected to other nodes.
