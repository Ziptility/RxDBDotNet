using System;
using System.Collections.Generic;
using HotChocolate;
using RxDBDotNet.Documents;

namespace RxDBDotNet.Tests.Subscriptions;

[GraphQLName("TenantStreamDocument")]
public sealed class TenantStreamDocument : IReplicatedDocument
{
    public required Guid Id { get; init; }

    public required string TenantId { get; init; }

    public required DateTimeOffset UpdatedAt { get; set; }

    public required bool IsDeleted { get; set; }

    public List<string>? Topics { get; init; }
}
