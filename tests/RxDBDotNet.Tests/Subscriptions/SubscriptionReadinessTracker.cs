using System.Threading;
using System.Threading.Tasks;

namespace RxDBDotNet.Tests.Subscriptions;

public sealed class SubscriptionReadinessTracker(int expectedSubscribers)
{
    private readonly TaskCompletionSource _allReady = new(TaskCreationOptions.RunContinuationsAsynchronously);
    private int _count;

    public void SignalSubscribed()
    {
        if (Interlocked.Increment(ref _count) >= expectedSubscribers)
        {
            _allReady.TrySetResult();
        }
    }

    public Task WaitAllSubscribedAsync(CancellationToken cancellationToken)
    {
        return _allReady.Task.WaitAsync(cancellationToken);
    }
}
