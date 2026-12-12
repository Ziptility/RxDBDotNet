using System;

namespace RxDBDotNet.Tests;

public sealed class PrecisionTestState
{
    public string WorkspaceNamePrefix { get; } = $"px{Guid.NewGuid():N}"[..9];
}
