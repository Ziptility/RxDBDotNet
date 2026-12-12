namespace RxDBDotNet.Tests.Subscriptions;

public sealed class SubscriptionResolverInvocationTracker
{
    public int InvocationCount { get; set; }

    public string? ObservedTenantClaim { get; set; }

    public string? ObservedCorrelationTag { get; set; }
}
