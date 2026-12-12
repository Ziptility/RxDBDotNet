// src\RxDBDotNet\Types\CheckpointDateTimeType.cs

using System;
using System.Globalization;
using HotChocolate.Language;
using HotChocolate.Types;

namespace RxDBDotNet.Types;

/// <summary>
///     Serializes replication checkpoint timestamps without discarding any fractional-second precision
///     representable by <see cref="DateTimeOffset" /> (seven fractional digits, matching 100-nanosecond ticks
///     and SQL Server <c>datetimeoffset(7)</c>) while remaining compatible with legacy three-digit ISO-8601
///     checkpoint inputs.
/// </summary>
public sealed class CheckpointDateTimeType : DateTimeType
{
    private const string LocalFormat = "yyyy-MM-ddTHH\\:mm\\:ss.fffffffzzz";
    private const string UtcFormat = "yyyy-MM-ddTHH\\:mm\\:ss.fffffffZ";

    /// <summary>
    ///     Initializes a new instance of the <see cref="CheckpointDateTimeType" /> class.
    /// </summary>
    public CheckpointDateTimeType()
        : base(
            "ReplicationCheckpointDateTime",
            "An ISO-8601 checkpoint timestamp. Outputs use seven fractional-second digits; inputs remain compatible with legacy three-digit values.",
            BindingBehavior.Explicit)
    {
        // The inherited DateTime scalar links to a specification that mandates three fractional-second digits.
        SpecifiedBy = null;
    }

    /// <inheritdoc />
    protected override StringValueNode ParseValue(DateTimeOffset runtimeValue)
    {
        return new StringValueNode(SerializeWithFullPrecision(runtimeValue));
    }

    /// <inheritdoc />
    public override bool TrySerialize(object? runtimeValue, out object? resultValue)
    {
        switch (runtimeValue)
        {
            case null:
                resultValue = null;
                return true;
            case DateTimeOffset dateTimeOffset:
                resultValue = SerializeWithFullPrecision(dateTimeOffset);
                return true;
            case DateTime dateTime:
                resultValue = SerializeWithFullPrecision(
                    new DateTimeOffset(dateTime.ToUniversalTime(), TimeSpan.Zero));
                return true;
            default:
                resultValue = null;
                return false;
        }
    }

    private static string SerializeWithFullPrecision(DateTimeOffset value)
    {
        return value.Offset == TimeSpan.Zero
            ? value.ToString(UtcFormat, CultureInfo.InvariantCulture)
            : value.ToString(LocalFormat, CultureInfo.InvariantCulture);
    }
}
