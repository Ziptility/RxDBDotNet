using System;
using System.Collections.Generic;
using System.Globalization;
using FluentAssertions;
using HotChocolate.Language;
using HotChocolate.Types;
using RxDBDotNet.Types;

namespace RxDBDotNet.Tests;

public sealed class CheckpointDateTimeTypeTests
{
    [Fact]
    public void Constructor_ShouldConfigureReplicationCheckpointScalarMetadata()
    {
        var scalar = new CheckpointDateTimeType();

        scalar.Name.Should().Be("ReplicationCheckpointDateTime");
        scalar.Bind.Should().Be(BindingBehavior.Explicit);
        scalar.SpecifiedBy.Should().BeNull("the built-in DateTime specification mandates three fractional digits");
    }

    [Fact]
    public void TrySerialize_ShouldPreserveSevenDigitsForUtcTimestamp()
    {
        var scalar = new CheckpointDateTimeType();
        var timestamp = new DateTimeOffset(2026, 3, 31, 12, 2, 1, TimeSpan.Zero)
            .AddTicks(4_900_045);

        var succeeded = scalar.TrySerialize(timestamp, out var serialized);

        succeeded.Should().BeTrue();
        serialized.Should().Be("2026-03-31T12:02:01.4900045Z");
    }

    [Fact]
    public void TrySerialize_ShouldAlwaysEmitSevenDigitsEvenWhenSubSecondIsZero()
    {
        var scalar = new CheckpointDateTimeType();
        var timestamp = new DateTimeOffset(2026, 3, 31, 12, 2, 1, TimeSpan.Zero);

        var succeeded = scalar.TrySerialize(timestamp, out var serialized);

        succeeded.Should().BeTrue();
        serialized.Should().Be("2026-03-31T12:02:01.0000000Z");
    }

    [Theory]
    [InlineData(-5, 0, "2026-03-31T12:02:01.4900045-05:00")]
    [InlineData(5, 30, "2026-03-31T12:02:01.4900045+05:30")]
    public void TrySerialize_ShouldPreserveSevenDigitsAndNonUtcOffset(int offsetHours, int offsetMinutes, string expected)
    {
        var scalar = new CheckpointDateTimeType();
        var offset = new TimeSpan(offsetHours, offsetMinutes, 0);
        var timestamp = new DateTimeOffset(2026, 3, 31, 12, 2, 1, offset)
            .AddTicks(4_900_045);

        var succeeded = scalar.TrySerialize(timestamp, out var serialized);

        succeeded.Should().BeTrue();
        serialized.Should().Be(expected);
    }

    [Fact]
    public void TrySerialize_ShouldSerializeNullAsNull()
    {
        var scalar = new CheckpointDateTimeType();

        var succeeded = scalar.TrySerialize(null, out var serialized);

        succeeded.Should().BeTrue();
        serialized.Should().BeNull();
    }

    [Fact]
    public void TrySerialize_ShouldSerializeUtcDateTimeWithSevenDigits()
    {
        var scalar = new CheckpointDateTimeType();
        var dateTime = new DateTime(2026, 3, 31, 12, 2, 1, DateTimeKind.Utc)
            .AddTicks(4_900_045);

        var succeeded = scalar.TrySerialize(dateTime, out var serialized);

        succeeded.Should().BeTrue();
        serialized.Should().Be("2026-03-31T12:02:01.4900045Z");
    }

    [Fact]
    public void TrySerialize_ShouldReturnFalseForUnsupportedRuntimeValue()
    {
        var scalar = new CheckpointDateTimeType();

        var succeeded = scalar.TrySerialize(42, out var serialized);

        succeeded.Should().BeFalse();
        serialized.Should().BeNull();
    }

    [Fact]
    public void ParseValue_ShouldProduceSevenDigitStringValueNode()
    {
        var scalar = new CheckpointDateTimeType();
        var utcTimestamp = new DateTimeOffset(2026, 3, 31, 12, 2, 1, TimeSpan.Zero)
            .AddTicks(4_900_045);
        var offsetTimestamp = new DateTimeOffset(2026, 3, 31, 12, 2, 1, TimeSpan.FromHours(-5))
            .AddTicks(4_900_045);

        var utcNode = scalar.ParseValue(utcTimestamp);
        var offsetNode = scalar.ParseValue(offsetTimestamp);

        utcNode.Should().BeOfType<StringValueNode>().Which.Value.Should().Be("2026-03-31T12:02:01.4900045Z");
        offsetNode.Should().BeOfType<StringValueNode>().Which.Value.Should().Be("2026-03-31T12:02:01.4900045-05:00");
    }

    [Theory]
    [InlineData("2026-03-31T12:02:01.490Z")]
    [InlineData("2026-03-31T12:02:01.4900045Z")]
    [InlineData("2026-03-31T12:02:01.490-05:00")]
    [InlineData("2026-03-31T12:02:01.4900045-05:00")]
    [InlineData("2026-03-31T12:02:01Z")]
    public void TryDeserialize_ShouldAcceptLegacyAndFullPrecisionCheckpoints(string serialized)
    {
        var scalar = new CheckpointDateTimeType();

        var succeeded = scalar.TryDeserialize(serialized, out var deserialized);

        succeeded.Should().BeTrue();
        deserialized.Should().Be(DateTimeOffset.Parse(serialized, CultureInfo.InvariantCulture));
    }

    [Fact]
    public void TryDeserialize_ShouldAcceptNullAndRejectInvalidStrings()
    {
        var scalar = new CheckpointDateTimeType();

        scalar.TryDeserialize(null, out var nullValue).Should().BeTrue();
        nullValue.Should().BeNull();

        scalar.TryDeserialize("not-a-timestamp", out var invalidValue).Should().BeFalse();
        invalidValue.Should().BeNull();
    }

    [Theory]
    [InlineData("2026-03-31T12:02:01.490Z")]
    [InlineData("2026-03-31T12:02:01.4900045Z")]
    [InlineData("2026-03-31T12:02:01.4900045-05:00")]
    public void ParseLiteral_ShouldPreserveTicksForLegacyAndSevenDigitLiterals(string literal)
    {
        var scalar = new CheckpointDateTimeType();

        var parsed = scalar.ParseLiteral(new StringValueNode(literal));

        parsed.Should().Be(DateTimeOffset.Parse(literal, CultureInfo.InvariantCulture));
    }
}
