using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.CompilerServices;
using System.Threading;
using System.Threading.Tasks;
using HotChocolate;
using HotChocolate.Resolvers;
using HotChocolate.Subscriptions;
using RxDBDotNet.Models;
using RxDBDotNet.Resolvers;

namespace RxDBDotNet.Tests.Subscriptions;

public sealed class ProjectingTenantSubscriptionResolver : SubscriptionResolver<TenantStreamDocument>
{
    public override IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> DocumentChangedStream(
        ITopicEventReceiver eventReceiver,
        List<string>? topics,
        IResolverContext context,
        CancellationToken cancellationToken)
    {
        var tenantId = context.GetUser()?.FindFirst("tenant_id")?.Value;
        var viewTag = context.ContextData.TryGetValue("ViewTag", out var tag) ? tag as string : null;

        return ProjectForSubscriberAsync(
            base.DocumentChangedStream(eventReceiver, topics, context, cancellationToken),
            tenantId,
            viewTag,
            cancellationToken);
    }

    private static async IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> ProjectForSubscriberAsync(
        IAsyncEnumerable<DocumentPullBulk<TenantStreamDocument>> source,
        string? allowedTenantId,
        string? viewTag,
        [EnumeratorCancellation] CancellationToken cancellationToken)
    {
        await foreach (var bulk in source.WithCancellation(cancellationToken))
        {
            var projectedDocs = bulk.Documents
                .Where(d => string.Equals(d.TenantId, allowedTenantId, StringComparison.Ordinal))
                .Select(d => new TenantStreamDocument
                {
                    Id = d.Id,
                    TenantId = d.TenantId,
                    UpdatedAt = d.UpdatedAt,
                    IsDeleted = d.IsDeleted,
                    Topics = [.. (d.Topics ?? []), $"projected:{viewTag}"],
                })
                .ToList();

            if (projectedDocs.Count > 0)
            {
                yield return new DocumentPullBulk<TenantStreamDocument>
                {
                    Documents = projectedDocs,
                    Checkpoint = bulk.Checkpoint,
                };
            }
        }
    }
}
