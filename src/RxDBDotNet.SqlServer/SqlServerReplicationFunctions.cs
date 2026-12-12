// src/RxDBDotNet.SqlServer/SqlServerReplicationFunctions.cs

using System;
using System.Linq;
using System.Reflection;
using Microsoft.EntityFrameworkCore;

namespace RxDBDotNet.SqlServer;

/// <summary>
/// Provides SQL Server replication query functions and EF Core LINQ helpers for
/// <c>MIN_ACTIVE_ROWVERSION()</c> pull visibility and database-side <c>SYSDATETIMEOFFSET()</c> timestamps.
/// </summary>
public static class SqlServerReplicationFunctions
{
    internal static readonly MethodInfo MinActiveRowVersionMethod =
        typeof(SqlServerReplicationFunctions).GetMethod(
            nameof(MinActiveRowVersion),
            BindingFlags.Public | BindingFlags.Static,
            Type.EmptyTypes)
        ?? throw new InvalidOperationException($"Could not locate {nameof(MinActiveRowVersion)} method.");

    internal static readonly MethodInfo SysDateTimeOffsetMethod =
        typeof(SqlServerReplicationFunctions).GetMethod(
            nameof(SysDateTimeOffset),
            BindingFlags.Public | BindingFlags.Static,
            Type.EmptyTypes)
        ?? throw new InvalidOperationException($"Could not locate {nameof(SysDateTimeOffset)} method.");

    internal static readonly MethodInfo IsRowVersionBeforeMinActiveMethod =
        typeof(SqlServerReplicationFunctions).GetMethod(
            nameof(IsRowVersionBeforeMinActive),
            BindingFlags.Public | BindingFlags.Static,
            [typeof(byte[])])
        ?? throw new InvalidOperationException($"Could not locate {nameof(IsRowVersionBeforeMinActive)} method.");

    internal static readonly MethodInfo IsRowVersionLessThanMethod =
        typeof(SqlServerReplicationFunctions).GetMethod(
            nameof(IsRowVersionLessThan),
            BindingFlags.Public | BindingFlags.Static,
            [typeof(byte[]), typeof(byte[])])
        ?? throw new InvalidOperationException($"Could not locate {nameof(IsRowVersionLessThan)} method.");

    /// <summary>
    /// Represents SQL Server's <c>MIN_ACTIVE_ROWVERSION()</c> built-in function inside EF Core LINQ queries.
    /// </summary>
    /// <returns>The lowest active <c>rowversion</c> in the current database (translated to SQL Server).</returns>
    /// <exception cref="NotSupportedException">Always thrown if invoked directly outside an EF Core query.</exception>
    public static byte[] MinActiveRowVersion()
    {
        throw new NotSupportedException(
            $"{nameof(MinActiveRowVersion)} is only supported inside EF Core SQL Server queries. "
            + "Ensure modelBuilder.ConfigureSqlServerReplication() is called in DbContext.OnModelCreating.");
    }

    /// <summary>
    /// Represents SQL Server's <c>SYSDATETIMEOFFSET()</c> built-in function inside EF Core LINQ queries and bulk updates.
    /// </summary>
    /// <returns>The current database server UTC/offset timestamp (translated to SQL Server).</returns>
    /// <exception cref="NotSupportedException">Always thrown if invoked directly outside an EF Core query.</exception>
    public static DateTimeOffset SysDateTimeOffset()
    {
        throw new NotSupportedException(
            $"{nameof(SysDateTimeOffset)} is only supported inside EF Core SQL Server queries. "
            + "Ensure modelBuilder.ConfigureSqlServerReplication() is called in DbContext.OnModelCreating.");
    }

    /// <summary>
    /// Evaluates <c>[RowVersion] &lt; MIN_ACTIVE_ROWVERSION()</c> in SQL Server EF Core LINQ queries
    /// so pull queries never observe rows written after the oldest uncommitted write transaction.
    /// </summary>
    /// <param name="rowVersion">The entity's SQL Server <c>rowversion</c> column value.</param>
    /// <returns><see langword="true"/> when <paramref name="rowVersion"/> precedes <c>MIN_ACTIVE_ROWVERSION()</c>.</returns>
    /// <exception cref="NotSupportedException">Always thrown if invoked directly outside an EF Core query.</exception>
    public static bool IsRowVersionBeforeMinActive(byte[] rowVersion)
    {
        ArgumentNullException.ThrowIfNull(rowVersion);

        throw new NotSupportedException(
            $"{nameof(IsRowVersionBeforeMinActive)} is only supported inside EF Core SQL Server queries. "
            + "Ensure modelBuilder.ConfigureSqlServerReplication() is called in DbContext.OnModelCreating.");
    }

    /// <summary>
    /// Compares two SQL Server <c>rowversion</c> values using T-SQL <c>&lt;</c> inside EF Core LINQ queries,
    /// with unsigned big-endian byte-order comparison when evaluated in memory.
    /// </summary>
    /// <param name="left">The left-hand <c>rowversion</c> value.</param>
    /// <param name="right">The right-hand <c>rowversion</c> value.</param>
    /// <returns><see langword="true"/> if <paramref name="left"/> is strictly less than <paramref name="right"/>.</returns>
    public static bool IsRowVersionLessThan(byte[] left, byte[] right)
    {
        ArgumentNullException.ThrowIfNull(left);
        ArgumentNullException.ThrowIfNull(right);

        return left.AsSpan().SequenceCompareTo(right) < 0;
    }

    /// <summary>
    /// Filters an <see cref="IQueryable{TEntity}"/> to only rows whose <c>rowversion</c> is strictly less than
    /// SQL Server's <c>MIN_ACTIVE_ROWVERSION()</c>, preventing RCSI pulls from skipping uncommitted transactions.
    /// </summary>
    /// <typeparam name="TEntity">The SQL Server replicated entity type.</typeparam>
    /// <param name="query">The entity query to filter.</param>
    /// <returns>A query filtered by <c>[RowVersion] &lt; MIN_ACTIVE_ROWVERSION()</c>.</returns>
    public static IQueryable<TEntity> FilterVisibleToPull<TEntity>(this IQueryable<TEntity> query)
        where TEntity : class, ISqlServerReplicatedEntity
    {
        ArgumentNullException.ThrowIfNull(query);

        return query.Where(entity => IsRowVersionBeforeMinActive(
            EF.Property<byte[]>(entity, nameof(ISqlServerReplicatedEntity.RowVersion))));
    }
}
