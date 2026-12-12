// src/RxDBDotNet.SqlServer/SqlServerReplicationDatabaseExtensions.cs

using System;
using System.Data;
using System.Globalization;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Storage;

namespace RxDBDotNet.SqlServer;

/// <summary>
/// Database-level SQL Server helpers for inspecting and enabling <c>READ_COMMITTED_SNAPSHOT</c> (RCSI).
/// </summary>
public static class SqlServerReplicationDatabaseExtensions
{
    private const string CheckRcsiSql =
        "SELECT CAST(is_read_committed_snapshot_on AS bit) FROM sys.databases WHERE database_id = DB_ID();";

    private const string EnableRcsiSql =
        "DECLARE @sql nvarchar(max) = N'ALTER DATABASE ' + QUOTENAME(DB_NAME()) + N' SET READ_COMMITTED_SNAPSHOT ON WITH ROLLBACK IMMEDIATE;'; "
        + "EXEC sp_executesql @sql;";

    /// <summary>
    /// Checks whether <c>READ_COMMITTED_SNAPSHOT</c> (RCSI) is enabled on the SQL Server database
    /// associated with <paramref name="database"/>.
    /// </summary>
    /// <param name="database">The EF Core <see cref="DatabaseFacade"/> targeting SQL Server.</param>
    /// <param name="cancellationToken">A token to cancel the operation.</param>
    /// <returns><see langword="true"/> if <c>is_read_committed_snapshot_on</c> is enabled; otherwise <see langword="false"/>.</returns>
    /// <exception cref="InvalidOperationException">Thrown when SQL Server does not return a valid RCSI state.</exception>
    public static async Task<bool> IsReadCommittedSnapshotEnabledAsync(
        this DatabaseFacade database,
        CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(database);

        var connection = database.GetDbConnection();
        var shouldClose = connection.State != ConnectionState.Open;
        if (shouldClose)
        {
            await connection.OpenAsync(cancellationToken).ConfigureAwait(false);
        }

        try
        {
            var command = connection.CreateCommand();
            await using (command.ConfigureAwait(false))
            {
                command.CommandText = CheckRcsiSql;
                command.Transaction = database.CurrentTransaction?.GetDbTransaction();

                var result = await command.ExecuteScalarAsync(cancellationToken).ConfigureAwait(false);
                if (result is null || result is DBNull)
                {
                    throw new InvalidOperationException(
                        "Unable to determine READ_COMMITTED_SNAPSHOT state from sys.databases for the current SQL Server database.");
                }

                return Convert.ToBoolean(result, CultureInfo.InvariantCulture);
            }
        }
        finally
        {
            if (shouldClose)
            {
                await connection.CloseAsync().ConfigureAwait(false);
            }
        }
    }

    /// <summary>
    /// Ensures <c>READ_COMMITTED_SNAPSHOT ON</c> is enabled on the SQL Server database associated with
    /// <paramref name="database"/>. No-ops when RCSI is already enabled.
    /// </summary>
    /// <remarks>
    /// SQL Server requires <c>ALTER DATABASE</c> to run outside a user transaction. When transitioning
    /// RCSI from disabled to enabled, this method uses <c>WITH ROLLBACK IMMEDIATE</c> and clears the
    /// SQL Server connection pool for that connection string so subsequent queries do not reuse closed sessions.
    /// </remarks>
    /// <param name="database">The EF Core <see cref="DatabaseFacade"/> targeting SQL Server.</param>
    /// <param name="cancellationToken">A token to cancel the operation.</param>
    /// <exception cref="InvalidOperationException">
    /// Thrown if invoked inside an active database transaction or if RCSI remains disabled after execution.
    /// </exception>
    public static async Task EnableReadCommittedSnapshotAsync(
        this DatabaseFacade database,
        CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(database);

        if (database.CurrentTransaction is not null)
        {
            throw new InvalidOperationException(
                "EnableReadCommittedSnapshotAsync cannot execute inside an active database transaction.");
        }

        if (await database.IsReadCommittedSnapshotEnabledAsync(cancellationToken).ConfigureAwait(false))
        {
            return;
        }

        var connection = database.GetDbConnection();
        var shouldClose = connection.State != ConnectionState.Open;
        if (shouldClose)
        {
            await connection.OpenAsync(cancellationToken).ConfigureAwait(false);
        }

        try
        {
            var command = connection.CreateCommand();
            await using (command.ConfigureAwait(false))
            {
                command.CommandText = EnableRcsiSql;
                await command.ExecuteNonQueryAsync(cancellationToken).ConfigureAwait(false);
            }
        }
        finally
        {
            if (shouldClose)
            {
                await connection.CloseAsync().ConfigureAwait(false);
            }
        }

        if (connection is SqlConnection sqlConnection)
        {
            SqlConnection.ClearPool(sqlConnection);
        }

        if (!await database.IsReadCommittedSnapshotEnabledAsync(cancellationToken).ConfigureAwait(false))
        {
            throw new InvalidOperationException(
                "Failed to enable READ_COMMITTED_SNAPSHOT ON on the target SQL Server database.");
        }
    }
}
