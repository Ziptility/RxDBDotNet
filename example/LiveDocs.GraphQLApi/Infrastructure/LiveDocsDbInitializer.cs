// example/LiveDocs.GraphQLApi/Infrastructure/LiveDocsDbInitializer.cs

using System;
using System.Threading.Tasks;
using LiveDocs.GraphQLApi.Data;
using LiveDocs.GraphQLApi.Models.Entities;
using LiveDocs.GraphQLApi.Models.Replication;
using LiveDocs.GraphQLApi.Security;
using Microsoft.EntityFrameworkCore;
using RxDBDotNet.SqlServer;

namespace LiveDocs.GraphQLApi.Infrastructure;

public static class LiveDocsDbInitializer
{
    private const string EnsureRowVersionColumnsSql = """
        IF OBJECT_ID(N'dbo.Workspaces', N'U') IS NOT NULL AND COL_LENGTH(N'dbo.Workspaces', N'RowVersion') IS NULL
            ALTER TABLE [dbo].[Workspaces] ADD [RowVersion] rowversion NOT NULL;
        IF OBJECT_ID(N'dbo.Users', N'U') IS NOT NULL AND COL_LENGTH(N'dbo.Users', N'RowVersion') IS NULL
            ALTER TABLE [dbo].[Users] ADD [RowVersion] rowversion NOT NULL;
        IF OBJECT_ID(N'dbo.LiveDocs', N'U') IS NOT NULL AND COL_LENGTH(N'dbo.LiveDocs', N'RowVersion') IS NULL
            ALTER TABLE [dbo].[LiveDocs] ADD [RowVersion] rowversion NOT NULL;
        """;

    public static async Task InitializeAsync()
    {
        await using var dbContext = new LiveDocsDbContext();
        dbContext.ValidateSqlServerReplicationModel();

        // Retry transient startup failures while SQL Server finishes initializing
        var strategy = new SqlServerRetryingExecutionStrategy(
            dbContext,
            maxRetryCount: 10,
            TimeSpan.FromSeconds(5),
            RetryIntervals);

        await strategy.ExecuteAsync(async () =>
        {
            try
            {
                await dbContext.Database.EnsureCreatedAsync();
            }
            catch
            {
                // ignore this error; the db exists
            }

            await dbContext.Database.ExecuteSqlRawAsync(EnsureRowVersionColumnsSql);
            await dbContext.Database.EnableReadCommittedSnapshotAsync();

            if (!await dbContext.Workspaces.AnyAsync())
            {
                await SeedDataAsync(dbContext);
            }
        });
    }

    private static readonly int[] RetryIntervals = { 0 };

    private static async Task SeedDataAsync(LiveDocsDbContext dbContext)
    {
        var rootWorkspace = new Workspace
        {
            Id = RT.Comb.Provider.Sql.Create(),
            Name = "Default Workspace",
            UpdatedAt = DateTimeOffset.UtcNow,
            IsDeleted = false,
            ReplicatedDocumentId = Guid.NewGuid(),
            Topics = [],
        };

        await dbContext.Workspaces.AddAsync(rootWorkspace);

        var systemAdminReplicatedUser = new ReplicatedUser
        {
            Id = Guid.NewGuid(),
            FirstName = "System",
            LastName = "Admin",
            Email = "systemadmin@livedocs.example.org",
            Role = UserRole.SystemAdmin,
            WorkspaceId = rootWorkspace.ReplicatedDocumentId,
            UpdatedAt = DateTimeOffset.UtcNow,
            IsDeleted = false,
        };

        // Generate a non-expiring JWT token for the system admin user
        // We'll use this in the client app to bootstrap the "logged in" state
        // since we are not supporting username and password login in this example application
        var tokenParameters = new TokenParameters
        {
            Expires = DateTime.MaxValue,
        };
        var nonExpiringToken = JwtUtil.GenerateJwtToken(systemAdminReplicatedUser, tokenParameters);

        var systemAdminUser = new User
        {
            Id = RT.Comb.Provider.Sql.Create(),
            FirstName = systemAdminReplicatedUser.FirstName,
            LastName = systemAdminReplicatedUser.LastName,
            Email = systemAdminReplicatedUser.Email,
            Role = systemAdminReplicatedUser.Role,
            JwtAccessToken = nonExpiringToken,
            WorkspaceId = rootWorkspace.Id,
            UpdatedAt = systemAdminReplicatedUser.UpdatedAt,
            IsDeleted = systemAdminReplicatedUser.IsDeleted,
            ReplicatedDocumentId = systemAdminReplicatedUser.Id,
            Topics = [],
        };

        await dbContext.Users.AddAsync(systemAdminUser);

        await dbContext.SaveChangesAsync();
    }
}
