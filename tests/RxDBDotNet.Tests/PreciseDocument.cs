using System;
using System.Collections.Generic;
using HotChocolate;
using RxDBDotNet.Documents;

namespace RxDBDotNet.Tests;

[GraphQLName("PreciseDocument")]
public sealed class PreciseDocument : IReplicatedDocument
{
    public required Guid Id { get; init; }

    public required DateTimeOffset UpdatedAt { get; set; }

    public required bool IsDeleted { get; set; }

    public List<string>? Topics { get; init; }
}
