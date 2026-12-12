using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.CompilerServices;
using System.Threading;
using System.Threading.Tasks;
using HotChocolate;
using HotChocolate.Execution;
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
        var signalingReceiver = new ReadinessSignalingTopicEventReceiver(eventReceiver, readiness);

        return FilterForTenantAsync(
            base.DocumentChangedStream(signalingReceiver, topics, context, cancellationToken),
            tenantId,
            cancellationToken);
    }

    private static async IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> FilterForTenantAsync(
        IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> source,
        string? allowedTenantId,
        [EnumeratorCancellation] CancellationToken cancellationToken)
    {
        await foreach (var bulk in source.WithCancellation(cancellationToken))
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

    private sealed class ReadinessSignalingTopicEventReceiver(
        ITopicEventReceiver inner,
        SubscriptionReadinessTracker readiness) : ITopicEventReceiver
    {
        public async ValueTask<ISourceStream<TMessage>> SubscribeAsync<TMessage>(
            string topicName,
            CancellationToken cancellationToken = default)
        {
            var stream = await inner.SubscribeAsync<TMessage>(topicName, cancellationToken);
            readiness.SignalSubscribed();
            return stream;
        }

        public async ValueTask<ISourceStream<TMessage>> SubscribeAsync<TMessage>(
            string topicName,
            int? bufferCapacity,
            TopicBufferFullMode? bufferFullMode,
            CancellationToken cancellationToken = default)
        {
            var stream = await inner.SubscribeAsync<TMessage>(topicName, bufferCapacity, bufferFullMode, cancellationToken);
            readiness.SignalSubscribed();
            return stream;
        }
    }
}
