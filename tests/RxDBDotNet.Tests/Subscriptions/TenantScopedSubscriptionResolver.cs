using System;
using System.Collections.Generic;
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

public sealed class TenantScopedSubscriptionResolver : SubscriptionResolver<TenantStreamDocument>
{
    public override IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> DocumentChangedStream(
        ITopicEventReceiver eventReceiver,
        List<string>? topics,
        IResolverContext context,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(eventReceiver);
        ArgumentNullException.ThrowIfNull(context);

        var tracker = context.Services.GetRequiredService<SubscriptionResolverInvocationTracker>();
        var user = context.GetUser();
        var tenantId = user?.FindFirst("tenant_id")?.Value;

        tracker.InvocationCount++;
        tracker.ObservedTenantClaim = tenantId;
        tracker.ObservedCorrelationTag = context.ContextData.TryGetValue("CorrelationTag", out var tag)
            ? tag as string
            : null;

        return FilterByTenantAsync(
            base.DocumentChangedStream(eventReceiver, topics, context, cancellationToken),
            tenantId,
            cancellationToken);
    }

    private static async IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> FilterByTenantAsync(
        IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> source,
        string? allowedTenantId,
        [EnumeratorCancellation] CancellationToken cancellationToken)
    {
        await foreach (var bulk in source.WithCancellation(cancellationToken))
        {
            if (bulk.Documents.Exists(d => string.Equals(d.TenantId, allowedTenantId, StringComparison.Ordinal)))
            {
                yield return bulk;
            }
        }
    }
}
