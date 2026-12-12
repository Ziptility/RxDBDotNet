// example/LiveDocs.GraphQLApi/Program.cs

using System;
using System.Net;
using System.Security.Claims;
using System.Threading.Tasks;
using HotChocolate.AspNetCore;
using LiveDocs.GraphQLApi.Data;
using LiveDocs.GraphQLApi.Infrastructure;
using LiveDocs.GraphQLApi.Models.Replication;
using LiveDocs.GraphQLApi.Security;
using LiveDocs.GraphQLApi.Services;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Http;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using RxDBDotNet.Extensions;
using RxDBDotNet.Security;
using RxDBDotNet.Services;
using StackExchange.Redis;

var builder = WebApplication.CreateBuilder(args);

var sqlConnectionString = ResolveSqlConnectionString(builder.Configuration);
var redisConnectionString = ResolveRedisConnectionString(builder.Configuration);

ConfigureServices(sqlConnectionString, redisConnectionString);

ConfigureGraphQL();

var app = builder.Build();

ConfigureApp();

await InitializeLiveDocsDbAsync(sqlConnectionString);

await app.RunAsync();

return;

void ConfigureServices(string dbConnectionString, string redisEndpoint)
{
    builder.Services.AddHealthChecks();

    ConfigureAuthorization();

    builder.Services.AddProblemDetails();

    builder.Services.AddCors(options =>
    {
        options.AddDefaultPolicy(corsPolicyBuilder =>
        {
            corsPolicyBuilder.WithOrigins(
                    "http://localhost:3000",
                    "http://localhost:3001")
                .AllowAnyHeader()
                .AllowAnyMethod()
                .AllowCredentials();
        });
    });

    builder.Services.AddDbContext<LiveDocsDbContext>(options =>
        options.UseSqlServer(
            dbConnectionString,
            sqlOptions => sqlOptions.EnableRetryOnFailure()));

    // Redis is required for Hot Chocolate subscriptions
    builder.Services.AddSingleton<IConnectionMultiplexer>(_ =>
        ConnectionMultiplexer.Connect(redisEndpoint));

    builder.Services
        .AddScoped<IDocumentService<ReplicatedUser>, UserService>()
        .AddScoped<IDocumentService<ReplicatedWorkspace>, WorkspaceService>()
        .AddScoped<IDocumentService<ReplicatedLiveDoc>, LiveDocService>();
}

void ConfigureGraphQL()
{
    builder.Services.AddGraphQLServer()
        .ModifyRequestOptions(o => o.IncludeExceptionDetails = true)
        .AddAuthorization()
        // Mutation conventions must be enabled for replication to work
        .AddMutationConventions()
        .AddReplication()
        .AddReplicatedDocument<ReplicatedLiveDoc>()
        .AddReplicatedDocument<ReplicatedUser>()
        .AddReplicatedDocument<ReplicatedWorkspace>()
        .AddRedisSubscriptions(provider => provider.GetRequiredService<IConnectionMultiplexer>());
}

void ConfigureAuthorization()
{
    builder.Services.AddScoped<AuthorizationHelper>();

    ConfigurePolicies();

    ConfigureAuthentication();
}

void ConfigurePolicies()
{
    builder.Services.AddAuthorizationBuilder()
        // The roles are hierarchical
        .AddPolicy(PolicyNames.HasStandardUserAccess,
            policy => policy.RequireClaim(
                ClaimTypes.Role,
                nameof(UserRole.StandardUser),
                nameof(UserRole.WorkspaceAdmin),
                nameof(UserRole.SystemAdmin)))
        .AddPolicy(PolicyNames.HasWorkspaceAdminAccess,
            policy => policy.RequireClaim(
                ClaimTypes.Role,
                nameof(UserRole.WorkspaceAdmin),
                nameof(UserRole.SystemAdmin)))
        .AddPolicy(PolicyNames.HasSystemAdminAccess,
            policy => policy.RequireClaim(
                ClaimTypes.Role,
                nameof(UserRole.SystemAdmin)));
}

void ConfigureAuthentication()
{
    builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
        .AddJwtBearer(options =>
        {
            options.Audience = JwtUtil.Audience;
            options.IncludeErrorDetails = true;
            options.RequireHttpsMetadata = false;
            options.TokenValidationParameters = JwtUtil.GetTokenValidationParameters();
            options.Events = new JwtBearerEvents
            {
                OnMessageReceived = _ => Task.CompletedTask,
                OnAuthenticationFailed = ctx =>
                {
                    ctx.Response.StatusCode = StatusCodes.Status401Unauthorized;
                    ctx.Fail(ctx.Exception);
                    return Task.CompletedTask;
                },
                OnForbidden = ctx =>
                {
                    ctx.Response.StatusCode = StatusCodes.Status403Forbidden;
                    ctx.Fail(nameof(HttpStatusCode.Forbidden));
                    return Task.CompletedTask;
                },
            };
        });
}

static string ResolveSqlConnectionString(IConfiguration configuration)
{
    var connectionString = configuration.GetConnectionString("sqldata");
    if (string.IsNullOrWhiteSpace(connectionString))
    {
        throw new InvalidOperationException(
            "The 'ConnectionStrings:sqldata' configuration value must be configured.");
    }

    return connectionString;
}

static string ResolveRedisConnectionString(IConfiguration configuration)
{
    var connectionString = configuration.GetConnectionString("redis");
    if (string.IsNullOrWhiteSpace(connectionString))
    {
        throw new InvalidOperationException(
            "The 'ConnectionStrings:redis' configuration value must be configured.");
    }

    return connectionString;
}

static Task InitializeLiveDocsDbAsync(string dbConnectionString)
{
    Environment.SetEnvironmentVariable(ConfigKeys.DbConnectionString, dbConnectionString);

    return LiveDocsDbInitializer.InitializeAsync();
}

void ConfigureApp()
{
    app.UseExceptionHandler();

    app.UseDeveloperExceptionPage();

    app.UseCors();

    app.UseAuthentication();

    app.UseAuthorization();

    app.UseWebSockets();

    app.MapHealthChecks("/health");

    app.MapGraphQL()
        .WithOptions(new GraphQLServerOptions
        {
            Tool =
            {
                Enable = true,
            },
        });
}
