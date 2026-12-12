using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.CompilerServices;
using System.Threading;
using System.Threading.Tasks;
using HotChocolate;
using HotChocolate.Resolvers;
using HotChocolate.Subscriptions;
using Microsoft.Extensions.DependencyInjection;
using RxDBDotNet.Models;
using RxDBDotNet.Resolvers;

namespace RxDBDotNet.Tests.Subscriptions;

public sealed class LiveRedisTenantSubscriptionResolver : SubscriptionResolver<TenantStreamDocument>
{
    public override IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> DocumentChangedStream(
        ITopicEventReceiver eventReceiver,
        List<string>? topics,
        IResolverContext context,
        CancellationToken cancellationToken)
    {
        var tenantId = context.GetUser()?.FindFirst("tenant_id")?.Value;
        var readiness = context.Services.GetRequiredService<SubscriptionReadinessTracker>();

        return StreamForTenantAsync(eventReceiver, topics, context, tenantId, readiness, cancellationToken);
    }

    private async IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> StreamForTenantAsync(
        ITopicEventReceiver eventReceiver,
        List<string>? topics,
        IResolverContext context,
        string? allowedTenantId,
        SubscriptionReadinessTracker readiness,
        [EnumeratorCancellation] CancellationToken cancellationToken)
    {
        readiness.SignalSubscribed();

        await foreach (var bulk in base.DocumentChangedStream(eventReceiver, topics, context, cancellationToken)
                           .WithCancellation(cancellationToken))
        {
            var matching = bulk.Documents
                .Where(d => string.Equals(d.TenantId, allowedTenantId, StringComparison.Ordinal))
                .ToList();

            if (matching.Count > 0)
            {
                yield return new DocumentPullBulk<TenantStreamDocument>
                {
                    Documents = matching,
                    Checkpoint = bulk.Checkpoint,
                };
            }
        }
    }
}
