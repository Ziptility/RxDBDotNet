using System;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using HotChocolate.Execution;
using HotChocolate.Subscriptions;
using Microsoft.Extensions.DependencyInjection;

namespace RxDBDotNet.Tests.Subscriptions;

public sealed class ReadinessSignalingTopicEventReceiver(
    ITopicEventReceiver inner,
    SubscriptionReadinessTracker readiness) : ITopicEventReceiver
{
    public static SubscriptionReadinessTracker Decorate(IServiceCollection services, int expectedSubscribers)
    {
        var readiness = new SubscriptionReadinessTracker(expectedSubscribers);
        var descriptor = services.LastOrDefault(
                d => d.ServiceType == typeof(ITopicEventReceiver) && !d.IsKeyedService)
            ?? throw new InvalidOperationException("ITopicEventReceiver must be registered before decorating.");

        services.Remove(descriptor);
        services.Add(new ServiceDescriptor(
            typeof(ITopicEventReceiver),
            sp =>
            {
                var inner = descriptor switch
                {
                    { ImplementationInstance: ITopicEventReceiver instance } => instance,
                    { ImplementationFactory: not null } => (ITopicEventReceiver)descriptor.ImplementationFactory(sp),
                    { ImplementationType: not null } => (ITopicEventReceiver)ActivatorUtilities.CreateInstance(sp, descriptor.ImplementationType),
                    _ => throw new InvalidOperationException("Unsupported ITopicEventReceiver service descriptor."),
                };

                return new ReadinessSignalingTopicEventReceiver(inner, readiness);
            },
            descriptor.Lifetime));

        return readiness;
    }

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
