using System.Collections.Generic;
using System.Threading;
using HotChocolate.Resolvers;
using HotChocolate.Subscriptions;
using RxDBDotNet.Models;
using RxDBDotNet.Resolvers;

namespace RxDBDotNet.Tests.Subscriptions;

public sealed class MutatingTopicsSubscriptionResolver : SubscriptionResolver<TenantStreamDocument>
{
    public override IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> DocumentChangedStream(
        ITopicEventReceiver eventReceiver,
        List<string>? topics,
        IResolverContext context,
        CancellationToken cancellationToken)
    {
        List<string> localTopics = topics is null ? ["t1"] : [.. topics];
        var stream = base.DocumentChangedStream(eventReceiver, localTopics, context, cancellationToken);
        localTopics.Add("t2");
        return stream;
    }
}
