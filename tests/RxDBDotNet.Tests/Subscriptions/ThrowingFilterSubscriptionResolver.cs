using System;
using System.Collections.Generic;
using System.Runtime.CompilerServices;
using System.Threading;
using System.Threading.Tasks;
using HotChocolate.Resolvers;
using HotChocolate.Subscriptions;
using RxDBDotNet.Models;
using RxDBDotNet.Resolvers;

namespace RxDBDotNet.Tests.Subscriptions;

public sealed class ThrowingFilterSubscriptionResolver : SubscriptionResolver<TenantStreamDocument>
{
    public override IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> DocumentChangedStream(
        ITopicEventReceiver eventReceiver,
        List<string>? topics,
        IResolverContext context,
        CancellationToken cancellationToken)
    {
        return FailOnEventAsync(
            base.DocumentChangedStream(eventReceiver, topics, context, cancellationToken),
            cancellationToken);
    }

    private static async IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> FailOnEventAsync(
        IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> source,
        [EnumeratorCancellation] CancellationToken cancellationToken)
    {
        await foreach (var _ in source.WithCancellation(cancellationToken))
        {
            throw new InvalidOperationException("Per-subscriber filter failed.");
        }

        yield break;
    }
}
