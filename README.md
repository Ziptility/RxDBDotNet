# RxDBDotNet

[![CI](https://github.com/Ziptility/RxDBDotNet/actions/workflows/ci.yml/badge.svg)](https://github.com/Ziptility/RxDBDotNet/actions/workflows/ci.yml)
[![CodeQL](https://github.com/Ziptility/RxDBDotNet/actions/workflows/github-code-scanning/codeql/badge.svg)](https://github.com/Ziptility/RxDBDotNet/security/code-scanning)
[![NuGet Version](https://img.shields.io/nuget/v/RxDBDotNet.svg)](https://www.nuget.org/packages/RxDBDotNet/)
[![NuGet Downloads](https://img.shields.io/nuget/dt/RxDBDotNet.svg)](https://www.nuget.org/packages/RxDBDotNet/)
[![codecov](https://codecov.io/github/Ziptility/RxDBDotNet/graph/badge.svg?token=VvuBJEsIHT)](https://codecov.io/github/Ziptility/RxDBDotNet)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://github.com/Ziptility/RxDBDotNet/blob/main/LICENSE)

**RxDBDotNet** is a .NET 8 server library that implements the [RxDB GraphQL replication protocol](https://rxdb.info/replication-graphql.html) on top of [Hot Chocolate](https://chillicream.com/docs/hotchocolate/v13) `13.x`, enabling offline-first, real-time synchronization between RxDB clients and ASP.NET Core backends.

## Features

- **Full RxDB Replication Protocol**: Generated `pull{Document}` queries, `push{Document}` conflict-detecting mutations, and `stream{Document}` WebSocket subscriptions for every registered document type.
- **Sub-Millisecond Checkpoint Precision**: Dedicated `ReplicationCheckpointDateTime` GraphQL scalar emitting 7-digit fractional-second ISO-8601 checkpoints (`datetimeoffset(7)` / `.NET` tick fidelity) with tie-tolerant `(UpdatedAt, Id)` pagination and legacy 3-digit input compatibility.
- **Defense-in-Depth Authorization**: ASP.NET Core policy enforcement across queries, mutations, and subscriptions—including upfront `Operation.Read` checks on push mutations, upfront all-operation batch write checks, and all-policy stacked evaluation.
- **Customizable Subscriptions & Multi-Scheme Auth**: Virtual `SubscriptionResolver<TDocument>` with `IResolverContext` access for tenant isolation and per-connection filtering, topic-based event fanout, and `graphql-transport-ws` JWT/OIDC authentication supporting multiple schemes and dynamic key rotation.
- **Protocol-Compliant Error Payloads**: Hot Chocolate mutation conventions with structured error unions (`AuthenticationError`, `UnauthorizedAccessError`, plus custom domain exceptions) and guaranteed non-null conflict arrays on mapped errors.
- **First-Class SQL Server Provider (`RxDBDotNet.SqlServer`)**: `v2.0.0` natively supports and is tested against SQL Server via the companion `RxDBDotNet.SqlServer` package—enforcing mandatory `RowVersion` optimistic concurrency control (`ExecutePushAsync` / `DocumentConcurrencyException` -> clean RxDB conflicts), RCSI `MIN_ACTIVE_ROWVERSION()` pull visibility, and database-side `SYSDATETIMEOFFSET()` timestamps—while core `RxDBDotNet` stays database-agnostic so contributors can build providers for additional databases.
- **Formally Verified & Property-Tested**: Exhaustively model-checked with TLA+/TLC (`formal/replication-protocol/RxDBReplicationProtocol.tla`) and validated with deterministic `CsCheck` property tests plus real SQL Server and Redis integration tests.

## Architecture Overview

For each type implementing `IReplicatedDocument` registered via `AddReplicatedDocument<TDocument>()`, RxDBDotNet extends your Hot Chocolate GraphQL schema with:

| Operation | Generated Field | Purpose |
| :--- | :--- | :--- |
| **Pull (Query)** | `pull{Document}(checkpoint, limit, where)` | Tie-tolerant `(UpdatedAt, Id)` checkpoint pagination with Hot Chocolate filtering |
| **Push (Mutation)** | `push{Document}(input)` | Conflict detection, upfront batch authorization, server-authoritative `UpdatedAt`, and non-null conflict array responses |
| **Live Stream (Subscription)** | `stream{Document}(headers, topics)` | Real-time `graphql-transport-ws` updates with JWT/OIDC auth, topic filtering, and optional custom `SubscriptionResolver<TDocument>` |

## Requirements

- **.NET 8.0 SDK / Runtime** (`net8.0`)
- **Hot Chocolate `13.x`** (`HotChocolate.AspNetCore`, `HotChocolate.Data`, `HotChocolate.Types`)

## Installation

```bash
dotnet add package RxDBDotNet
```

For **SQL Server** (the natively supported and integration-tested database provider in `v2.0.0`), also install the companion `RxDBDotNet.SqlServer` package:

```bash
dotnet add package RxDBDotNet.SqlServer
```

Core `RxDBDotNet` stays database-agnostic (`IDocumentService<TDocument>`, `ExecutePushAsync`, `DocumentConcurrencyException`) so applications and community contributors can integrate additional databases without taking a SQL Server dependency.

When using `.AddAuthorization()` on `AddGraphQLServer()`, also install `HotChocolate.AspNetCore.Authorization` (`13.x`). For multi-instance Redis subscriptions (`.AddRedisSubscriptions(...)`), install `HotChocolate.Subscriptions.Redis` (`13.x`).

## Quick Start

### 1. Define a Replicated Document

```csharp
using RxDBDotNet.Documents;

public class Workspace : IReplicatedDocument
{
    public required Guid Id { get; init; }
    public required string Name { get; set; }
    public required DateTimeOffset UpdatedAt { get; set; }
    public required bool IsDeleted { get; set; }
    public List<string>? Topics { get; set; }
}
```

> **Note:** Keep `UpdatedAt` settable on `IReplicatedDocument` implementations so `MutationResolver<TDocument>` can overwrite untrusted client clocks with server-authoritative timestamps on every push.

### 2. Implement `IDocumentService<TDocument>` (or Use `RxDBDotNet.SqlServer`)

On **SQL Server**, inherit `SqlServerDocumentService<TDbContext, TEntity, TDocument>` from [`RxDBDotNet.SqlServer`](https://github.com/Ziptility/RxDBDotNet/blob/main/src/RxDBDotNet.SqlServer/README.md) (implementing `ISqlServerReplicatedEntity` with a `[Timestamp] byte[] RowVersion` token, calling `modelBuilder.ConfigureSqlServerReplication()`, and enabling `READ_COMMITTED_SNAPSHOT ON`). It enforces `RowVersion` optimistic concurrency control, translates concurrent update/delete and duplicate-create (`2627`/`2601`) races into clean RxDB conflicts, filters pulls with `RowVersion < MIN_ACTIVE_ROWVERSION()`, stamps `UpdatedAt` via SQL Server `SYSDATETIMEOFFSET()`, and publishes subscription events strictly post-commit. See [example/LiveDocs.GraphQLApi](https://github.com/Ziptility/RxDBDotNet/tree/main/example/LiveDocs.GraphQLApi) for the complete reference implementation.

For other databases, implement `RxDBDotNet.Services.IDocumentService<TDocument>` directly (optionally overriding `ExecutePushAsync` and throwing `DocumentConcurrencyException` on write races):

```csharp
using RxDBDotNet.Services;

public sealed class WorkspaceService : IDocumentService<Workspace>
{
    public IQueryable<Workspace> GetQueryableDocuments() => /* AsNoTracking() queryable */;
    public Task<List<Workspace>> ExecuteQueryAsync(IQueryable<Workspace> query, CancellationToken ct) => /* materialize query */;
    public Task<Workspace?> GetDocumentByIdAsync(Guid id, CancellationToken ct) => /* fetch by ID or null */;
    public Task<Workspace> CreateDocumentAsync(Workspace document, CancellationToken ct) => /* stage insert */;
    public Task<Workspace> UpdateDocumentAsync(Workspace document, CancellationToken ct) => /* stage update */;
    public Task<Workspace> MarkAsDeletedAsync(Workspace document, CancellationToken ct) => /* stage soft delete */;
    public bool AreDocumentsEqual(Workspace document1, Workspace document2) => /* content equality */;
    public Task SaveChangesAsync(CancellationToken ct) => /* commit atomically & publish events */;
    // Optional: override ExecutePushAsync to wrap categorization + persistence in a transaction/execution strategy
}
```

### 3. Register Replication Services in `Program.cs`

```csharp
using RxDBDotNet.Extensions;
using RxDBDotNet.Security;
using RxDBDotNet.Services;

builder.Services.AddScoped<IDocumentService<Workspace>, WorkspaceService>();

builder.Services
    .AddGraphQLServer()
    .AddAuthorization()
    // Mutation conventions must be enabled for replication push payloads
    .AddMutationConventions()
    .AddReplication()
    // Register with default SubscriptionResolver<Workspace>
    .AddReplicatedDocument<Workspace>(options =>
    {
        options.Security
            .RequirePolicyToRead("CanReadWorkspace")
            .RequirePolicy(Operation.Create | Operation.Update | Operation.Delete, "IsWorkspaceAdmin");
    })
    // Or register with a custom SubscriptionResolver<TDocument> subclass for per-connection filtering
    // .AddReplicatedDocument<Workspace, WorkspaceSubscriptionResolver>()
    .AddInMemorySubscriptions(); // Use AddRedisSubscriptions(...) for multi-instance deployments

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();
app.UseWebSockets();
app.MapGraphQL();

app.Run();
```

For full server setup, custom error types, and client integration details, see [docs/getting-started.md](https://github.com/Ziptility/RxDBDotNet/blob/main/docs/getting-started.md).

## Security & Authorization Highlights

- **Read policies gate push mutations**: Any `Operation.Read` policy configured on a document type is enforced before reading stored documents or returning early on empty push batches, preventing unauthorized conflict-response disclosure.
- **Upfront all-operation batch write authorization**: Conflict-free mixed batches (`Create`, `Update`, and soft `Delete`) authorize every required write operation before invoking any mutating `IDocumentService<TDocument>` method, preventing partial writes.
- **Stacked policies evaluate all matches**: Registering multiple policies for the same operation requires every matching policy to succeed.
- **Non-null push conflict arrays**: Mapped errors (`AuthenticationError`, `UnauthorizedAccessError`, and custom `DocumentOptions<TDocument>.Errors`) always return `[]` for the push payload's document field instead of `null`.
- **Database provider & persistence responsibilities**: In `v2.0.0`, SQL Server is natively supported and tested via `RxDBDotNet.SqlServer` (`RowVersion` OCC, RCSI `MIN_ACTIVE_ROWVERSION()` pull visibility, and database-side `SYSDATETIMEOFFSET()` timestamps). Custom `IDocumentService<TDocument>` implementations for other databases must enforce equivalent optimistic concurrency control (or serialized transactions) and commit-order visibility/timestamps.

See [docs/security-model.md](https://github.com/Ziptility/RxDBDotNet/blob/main/docs/security-model.md) and [docs/authentication-and-subscriptions.md](https://github.com/Ziptility/RxDBDotNet/blob/main/docs/authentication-and-subscriptions.md) for the complete security and authentication specification.

## 7-Digit Checkpoint Precision

`Checkpoint.UpdatedAt` and `{Document}InputCheckpoint.UpdatedAt` use the dedicated `ReplicationCheckpointDateTime` scalar (`CheckpointDateTimeType`), emitting seven fractional-second digits (`yyyy-MM-ddTHH:mm:ss.fffffffZ`) so sub-millisecond `.NET` `DateTimeOffset` and SQL Server `datetimeoffset(7)` values round-trip without truncation while retaining compatibility with legacy 3-digit inputs. Document `UpdatedAt` fields remain on Hot Chocolate's standard `DateTime` scalar.

Clients should treat `response.checkpoint` as an opaque resume token and echo it verbatim rather than deriving checkpoints from document `updatedAt` fields or `Date.prototype.toISOString()`. See [docs/checkpoint-precision.md](https://github.com/Ziptility/RxDBDotNet/blob/main/docs/checkpoint-precision.md).

## Formal Verification & Property Testing

RxDBDotNet pairs its test suite with an executable TLA+ protocol specification ([formal/replication-protocol/RxDBReplicationProtocol.tla](https://github.com/Ziptility/RxDBDotNet/blob/main/formal/replication-protocol/RxDBReplicationProtocol.tla)) verified by TLC via [`./scripts/check_tla.sh`](https://github.com/Ziptility/RxDBDotNet/blob/main/scripts/check_tla.sh):

- **`Protocol.cfg`** exhaustively verifies six safety invariants (`TypeOK`, `NoUnauthorizedDisclosure`, `NoPartialBatchWrite`, `NoLostCommittedUpdate`, `CheckpointMonotonicity`, `NoSkippedDocumentAcrossTies`) and two liveness properties (`EventualPullTermination`, `EventualClientConvergence`) with deadlock checking enabled.
- **Five `Finding*.cfg` counterexamples** mechanically prove that relaxing read-before-push, upfront batch write authorization, host OCC, commit-order timestamps, or full checkpoint precision violates the corresponding protocol guarantee.
- **Deterministic `CsCheck` property tests** ([tests/RxDBDotNet.Tests/ReplicationPropertyTests.cs](https://github.com/Ziptility/RxDBDotNet/blob/main/tests/RxDBDotNet.Tests/ReplicationPropertyTests.cs)) validate scalar serialization, tie-tolerant pull pagination, and push authorization/atomicity across randomized scenarios with anti-vacuity witnesses.

See [docs/formal-verification.md](https://github.com/Ziptility/RxDBDotNet/blob/main/docs/formal-verification.md) for details and instructions on running TLC locally.

## Full-Stack Example Application

The `example/` directory provides a complete local-first stack using Docker Compose (no .NET Aspire dependency):

- [example/docker-compose.yml](https://github.com/Ziptility/RxDBDotNet/blob/main/example/docker-compose.yml): SQL Server 2022 (`127.0.0.1:1146`) and Redis 7 (`localhost:6380`).
- [example/LiveDocs.GraphQLApi](https://github.com/Ziptility/RxDBDotNet/tree/main/example/LiveDocs.GraphQLApi): .NET 8 GraphQL API using RxDBDotNet (`http://localhost:5414/graphql`, `/health`).
- [example/livedocs-client](https://github.com/Ziptility/RxDBDotNet/tree/main/example/livedocs-client): Next.js + RxDB frontend (`http://localhost:3000`).

Prerequisites: `.NET 8.0 SDK`, `Node.js 22+`, `npm`, and Docker (or a compatible container runtime with Compose).

```bash
# 1. Start SQL Server and Redis from the repository root
docker compose -f example/docker-compose.yml up -d

# 2. Run the GraphQL API (http://localhost:5414/graphql)
dotnet run --project example/LiveDocs.GraphQLApi
```

Override `ConnectionStrings__sqldata` or `ConnectionStrings__redis` if you customize local ports or `MSSQL_SA_PASSWORD`. Follow [example/livedocs-client/README.md](https://github.com/Ziptility/RxDBDotNet/blob/main/example/livedocs-client/README.md#running-the-example) to configure `.env.local` and start the Next.js RxDB client (`http://localhost:3000`), and see the rest of that guide for client query builders and replication wiring details.

## Documentation

- [Getting Started](https://github.com/Ziptility/RxDBDotNet/blob/main/docs/getting-started.md) — Server setup, `IDocumentService<TDocument>`, generated schema, and custom errors.
- [Authentication and Subscriptions](https://github.com/Ziptility/RxDBDotNet/blob/main/docs/authentication-and-subscriptions.md) — WebSocket JWT/OIDC multi-scheme auth, topic filtering, and custom `SubscriptionResolver<TDocument>` subclasses.
- [Security Model](https://github.com/Ziptility/RxDBDotNet/blob/main/docs/security-model.md) — Policy enforcement guarantees, non-null error payloads, and host persistence contracts.
- [Checkpoint Precision](https://github.com/Ziptility/RxDBDotNet/blob/main/docs/checkpoint-precision.md) — `ReplicationCheckpointDateTime` 7-digit precision, `(UpdatedAt, Id)` tie traversal, and client echo rules.
- [Formal Verification](https://github.com/Ziptility/RxDBDotNet/blob/main/docs/formal-verification.md) — TLA+/TLC model checking, contract boundaries, and `CsCheck` property tests.
- [Migrating from v1 to v2](https://github.com/Ziptility/RxDBDotNet/blob/main/docs/migration-v1-to-v2.md) — Breaking changes and upgrade checklist for `v2.0.0`.

## Community & Governance

- [Intent](https://github.com/Ziptility/RxDBDotNet/blob/main/INTENT.md) — Durable Owner Contract, core architectural invariants, and Radical Simplicity principles.
- [Contributing Guide](https://github.com/Ziptility/RxDBDotNet/blob/main/CONTRIBUTING.md) and [AGENTS.md](https://github.com/Ziptility/RxDBDotNet/blob/main/AGENTS.md)
- [Changelog](https://github.com/Ziptility/RxDBDotNet/blob/main/CHANGELOG.md)
- [Governance](https://github.com/Ziptility/RxDBDotNet/blob/main/GOVERNANCE.md)
- [Security Policy](https://github.com/Ziptility/RxDBDotNet/blob/main/SECURITY.md)
- [Code of Conduct](https://github.com/Ziptility/RxDBDotNet/blob/main/CODE_OF_CONDUCT.md)
- [MIT License](https://github.com/Ziptility/RxDBDotNet/blob/main/LICENSE)
