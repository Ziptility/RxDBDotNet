// src/RxDBDotNet.SqlServer/SqlServerReplicationModelBuilderExtensions.cs

using System;
using System.Collections.Generic;
using System.Linq;
using System.Linq.Expressions;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Microsoft.EntityFrameworkCore.Query.SqlExpressions;

namespace RxDBDotNet.SqlServer;

/// <summary>
/// Extension methods for configuring and validating SQL Server replication metadata on an EF Core model.
/// </summary>
public static class SqlServerReplicationModelBuilderExtensions
{
    private const string RowVersionColumnType = "rowversion";
    private const string TimestampColumnType = "timestamp";
    private const string UpdatedAtColumnType = "datetimeoffset(7)";

    /// <summary>
    /// Registers SQL Server replication database functions (<c>MIN_ACTIVE_ROWVERSION()</c> and
    /// <c>SYSDATETIMEOFFSET()</c>) on the EF Core <see cref="ModelBuilder"/> without modifying entity mappings.
    /// </summary>
    /// <param name="modelBuilder">The EF Core model builder.</param>
    /// <returns>The same <see cref="ModelBuilder"/> instance for chaining.</returns>
    public static ModelBuilder UseSqlServerReplicationFunctions(this ModelBuilder modelBuilder)
    {
        ArgumentNullException.ThrowIfNull(modelBuilder);

        modelBuilder
            .HasDbFunction(SqlServerReplicationFunctions.MinActiveRowVersionMethod)
            .HasTranslation(_ => new SqlFunctionExpression(
                functionName: "MIN_ACTIVE_ROWVERSION",
                arguments: Array.Empty<SqlExpression>(),
                nullable: false,
                argumentsPropagateNullability: Array.Empty<bool>(),
                type: typeof(byte[]),
                typeMapping: null));

        modelBuilder
            .HasDbFunction(SqlServerReplicationFunctions.SysDateTimeOffsetMethod)
            .HasTranslation(_ => new SqlFunctionExpression(
                functionName: "SYSDATETIMEOFFSET",
                arguments: Array.Empty<SqlExpression>(),
                nullable: false,
                argumentsPropagateNullability: Array.Empty<bool>(),
                type: typeof(DateTimeOffset),
                typeMapping: null));

        modelBuilder
            .HasDbFunction(SqlServerReplicationFunctions.IsRowVersionBeforeMinActiveMethod)
            .HasTranslation(args =>
            {
                var rowVersionExpression = args[0];
                var minActiveRowVersionExpression = new SqlFunctionExpression(
                    functionName: "MIN_ACTIVE_ROWVERSION",
                    arguments: Array.Empty<SqlExpression>(),
                    nullable: false,
                    argumentsPropagateNullability: Array.Empty<bool>(),
                    type: typeof(byte[]),
                    typeMapping: rowVersionExpression.TypeMapping);

                return new SqlBinaryExpression(
                    ExpressionType.LessThan,
                    rowVersionExpression,
                    minActiveRowVersionExpression,
                    typeof(bool),
                    typeMapping: null);
            });

        modelBuilder
            .HasDbFunction(SqlServerReplicationFunctions.IsRowVersionLessThanMethod)
            .HasTranslation(args => new SqlBinaryExpression(
                ExpressionType.LessThan,
                args[0],
                args[1],
                typeof(bool),
                typeMapping: null));

        return modelBuilder;
    }

    /// <summary>
    /// Configures SQL Server replication functions and applies <c>rowversion</c>, <c>datetimeoffset(7)</c>,
    /// and unique <see cref="ISqlServerReplicatedEntity.ReplicatedDocumentId"/> configuration to every
    /// registered <see cref="ISqlServerReplicatedEntity"/> in the model.
    /// </summary>
    /// <remarks>
    /// Call this method after registering all replicated entity types in <c>OnModelCreating</c>.
    /// </remarks>
    /// <param name="modelBuilder">The EF Core model builder.</param>
    /// <returns>The same <see cref="ModelBuilder"/> instance for chaining.</returns>
    public static ModelBuilder ConfigureSqlServerReplication(this ModelBuilder modelBuilder)
    {
        ArgumentNullException.ThrowIfNull(modelBuilder);

        modelBuilder.UseSqlServerReplicationFunctions();

        var replicatedEntityTypes = modelBuilder.Model
            .GetEntityTypes()
            .Where(entityType =>
                !entityType.IsOwned()
                && typeof(ISqlServerReplicatedEntity).IsAssignableFrom(entityType.ClrType))
            .ToList();

        foreach (var entityType in replicatedEntityTypes)
        {
            ConfigureReplicatedEntity(modelBuilder.Entity(entityType.ClrType), entityType);
        }

        return modelBuilder;
    }

    /// <summary>
    /// Configures a single <see cref="ISqlServerReplicatedEntity"/> type with a SQL Server <c>rowversion</c>
    /// concurrency token, 7-digit <c>datetimeoffset(7)</c> precision on <see cref="ISqlServerReplicatedEntity.UpdatedAt"/>,
    /// and a unique index on <see cref="ISqlServerReplicatedEntity.ReplicatedDocumentId"/> if no unique key or index exists.
    /// </summary>
    /// <typeparam name="TEntity">The SQL Server replicated entity type.</typeparam>
    /// <param name="entityBuilder">The EF Core entity type builder.</param>
    /// <returns>The same <see cref="EntityTypeBuilder{TEntity}"/> instance for chaining.</returns>
    public static EntityTypeBuilder<TEntity> ConfigureSqlServerReplicatedEntity<TEntity>(
        this EntityTypeBuilder<TEntity> entityBuilder)
        where TEntity : class, ISqlServerReplicatedEntity
    {
        ArgumentNullException.ThrowIfNull(entityBuilder);

        ConfigureReplicatedEntity(entityBuilder, entityBuilder.Metadata);
        return entityBuilder;
    }

    /// <summary>
    /// Validates that every <see cref="ISqlServerReplicatedEntity"/> in the <see cref="DbContext"/> model
    /// has a properly configured SQL Server <c>rowversion</c> concurrency token and that the SQL Server
    /// replication database functions are registered.
    /// </summary>
    /// <param name="dbContext">The <see cref="DbContext"/> whose model should be validated.</param>
    /// <exception cref="InvalidOperationException">
    /// Thrown immediately if any replicated entity lacks a SQL Server <c>rowversion</c> concurrency token
    /// or if required SQL Server replication functions are missing.
    /// </exception>
    public static void ValidateSqlServerReplicationModel(this DbContext dbContext)
    {
        ArgumentNullException.ThrowIfNull(dbContext);
        dbContext.Model.ValidateSqlServerReplicationModel();
    }

    /// <summary>
    /// Validates that every <see cref="ISqlServerReplicatedEntity"/> in the EF Core <see cref="IModel"/>
    /// has a properly configured SQL Server <c>rowversion</c> concurrency token and that the SQL Server
    /// replication database functions are registered.
    /// </summary>
    /// <param name="model">The EF Core model to validate.</param>
    /// <exception cref="InvalidOperationException">
    /// Thrown immediately if any replicated entity lacks a SQL Server <c>rowversion</c> concurrency token
    /// or if required SQL Server replication functions are missing.
    /// </exception>
    public static void ValidateSqlServerReplicationModel(this IModel model)
    {
        ArgumentNullException.ThrowIfNull(model);

        var replicatedEntityTypes = model
            .GetEntityTypes()
            .Where(entityType =>
                !entityType.IsOwned()
                && typeof(ISqlServerReplicatedEntity).IsAssignableFrom(entityType.ClrType))
            .ToList();

        foreach (var entityType in replicatedEntityTypes)
        {
            ValidateRowVersionProperty(entityType);
        }

        ValidateRequiredDbFunctions(model, replicatedEntityTypes.FirstOrDefault()?.DisplayName());
    }

    /// <summary>
    /// Validates that <typeparamref name="TEntity"/> is mapped in <paramref name="model"/> with a properly
    /// configured SQL Server <c>rowversion</c> concurrency token and that required replication database functions
    /// are registered.
    /// </summary>
    /// <typeparam name="TEntity">The SQL Server replicated entity type to validate.</typeparam>
    /// <param name="model">The EF Core model to inspect.</param>
    /// <exception cref="InvalidOperationException">
    /// Thrown immediately if <typeparamref name="TEntity"/> is unmapped, lacks a SQL Server <c>rowversion</c>
    /// concurrency token, or if required SQL Server replication functions are missing.
    /// </exception>
    public static void ValidateSqlServerReplicatedEntity<TEntity>(this IModel model)
        where TEntity : class, ISqlServerReplicatedEntity
    {
        ArgumentNullException.ThrowIfNull(model);

        var entityType = model.FindEntityType(typeof(TEntity))
            ?? throw new InvalidOperationException(
                $"Entity type '{typeof(TEntity).FullName}' is not mapped in the EF Core model.");

        ValidateRowVersionProperty(entityType);
        ValidateRequiredDbFunctions(model, entityType.DisplayName());
    }

    private static void ConfigureReplicatedEntity(EntityTypeBuilder entityBuilder, IMutableEntityType entityType)
    {
        entityBuilder.Property(nameof(ISqlServerReplicatedEntity.RowVersion))
            .IsRowVersion()
            .IsRequired();

        entityBuilder.Property(nameof(ISqlServerReplicatedEntity.UpdatedAt))
            .IsRequired()
            .HasColumnType(UpdatedAtColumnType);

        if (!HasUniqueConstraintOnReplicatedDocumentId(entityType))
        {
            entityBuilder.HasIndex(nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId))
                .IsUnique();
        }
    }

    private static bool HasUniqueConstraintOnReplicatedDocumentId(IReadOnlyEntityType entityType)
    {
        const string propertyName = nameof(ISqlServerReplicatedEntity.ReplicatedDocumentId);

        var hasUniqueKey = entityType.GetKeys()
            .Any(key => key.Properties.Count == 1
                        && string.Equals(key.Properties[0].Name, propertyName, StringComparison.Ordinal));
        if (hasUniqueKey)
        {
            return true;
        }

        return entityType.GetIndexes()
            .Any(index => index.IsUnique
                          && index.Properties.Count == 1
                          && string.Equals(index.Properties[0].Name, propertyName, StringComparison.Ordinal));
    }

    private static void ValidateRowVersionProperty(IEntityType entityType)
    {
        const string rowVersionName = nameof(ISqlServerReplicatedEntity.RowVersion);
        var rowVersionProperty = entityType.FindProperty(rowVersionName);

        if (rowVersionProperty is null)
        {
            throw new InvalidOperationException(
                $"Replicated SQL Server entity '{entityType.DisplayName()}' does not map property '{rowVersionName}'. "
                + "Configure it as a SQL Server rowversion concurrency token using [Timestamp], .IsRowVersion(), "
                + "or modelBuilder.ConfigureSqlServerReplication().");
        }

        var columnType = rowVersionProperty.GetColumnType();
        var isRowVersionColumn =
            string.Equals(columnType, RowVersionColumnType, StringComparison.OrdinalIgnoreCase)
            || string.Equals(columnType, TimestampColumnType, StringComparison.OrdinalIgnoreCase);

        if (!rowVersionProperty.IsConcurrencyToken
            || rowVersionProperty.ValueGenerated != ValueGenerated.OnAddOrUpdate
            || !isRowVersionColumn)
        {
            throw new InvalidOperationException(
                $"Replicated SQL Server entity '{entityType.DisplayName()}' must configure '{rowVersionName}' as a "
                + "SQL Server 'rowversion' concurrency token (IsConcurrencyToken=true, ValueGenerated=OnAddOrUpdate, "
                + $"ColumnType='rowversion'). Actual configuration: IsConcurrencyToken={rowVersionProperty.IsConcurrencyToken}, "
                + $"ValueGenerated={rowVersionProperty.ValueGenerated}, ColumnType='{columnType}'. "
                + "Use [Timestamp], .IsRowVersion(), or modelBuilder.ConfigureSqlServerReplication().");
        }
    }

    private static void ValidateRequiredDbFunctions(IModel model, string? entityDisplayName)
    {
        var missingFunctions = new List<string>();

        if (model.FindDbFunction(SqlServerReplicationFunctions.IsRowVersionBeforeMinActiveMethod) is null)
        {
            missingFunctions.Add(nameof(SqlServerReplicationFunctions.IsRowVersionBeforeMinActive));
        }

        if (model.FindDbFunction(SqlServerReplicationFunctions.SysDateTimeOffsetMethod) is null)
        {
            missingFunctions.Add(nameof(SqlServerReplicationFunctions.SysDateTimeOffset));
        }

        if (missingFunctions.Count > 0)
        {
            var contextDescription = string.IsNullOrEmpty(entityDisplayName)
                ? "the EF Core model"
                : $"entity '{entityDisplayName}'";

            throw new InvalidOperationException(
                $"SQL Server replication database functions ({string.Join(", ", missingFunctions)}) are not registered on "
                + $"{contextDescription}. Call modelBuilder.ConfigureSqlServerReplication() or "
                + "modelBuilder.UseSqlServerReplicationFunctions() in DbContext.OnModelCreating.");
        }
    }
}
