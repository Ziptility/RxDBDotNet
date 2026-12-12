// src\RxDBDotNet\Security\AuthorizationHelper.cs

using System;
using System.Collections.Generic;
using System.Security.Authentication;
using System.Security.Claims;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Authorization;
using RxDBDotNet.Configuration;
using RxDBDotNet.Documents;

namespace RxDBDotNet.Security;

/// <summary>
/// Provides helper methods for authorizing users for specific document operations based on security policies.
/// </summary>
public sealed class AuthorizationHelper
{
    private readonly IAuthorizationService _authorizationService;

    /// <summary>
    /// Initializes a new instance of the <see cref="AuthorizationHelper"/> class.
    /// </summary>
    /// <param name="authorizationService">The service used to handle authorization checks.</param>
    public AuthorizationHelper(IAuthorizationService authorizationService)
    {
        ArgumentNullException.ThrowIfNull(authorizationService);
        _authorizationService = authorizationService;
    }

    /// <summary>
    /// Authorizes a user for a specific document operation based on provided security options.
    /// Every policy requirement matching the document operation must succeed.
    /// </summary>
    /// <typeparam name="TDocument">The type of the document being operated on.</typeparam>
    /// <param name="currentUser">The current user attempting the operation.</param>
    /// <param name="documentOperation">The operation being performed on the document.</param>
    /// <param name="securityOptions">The security options containing policy requirements for the document operation.</param>
    /// <exception cref="ArgumentNullException">Thrown when <paramref name="documentOperation"/> is null.</exception>
    /// <exception cref="AuthenticationException">Thrown when the current user is not authenticated.</exception>
    /// <exception cref="UnauthorizedAccessException">Thrown when the user does not have the necessary permissions.</exception>
    /// <returns>A task representing the asynchronous authorization operation.</returns>
    public async Task AuthorizeAsync<TDocument>(
        ClaimsPrincipal? currentUser,
        DocumentOperation documentOperation,
        DocumentSecurityOptions<TDocument>? securityOptions) where TDocument : IReplicatedDocument
    {
        ArgumentNullException.ThrowIfNull(documentOperation);

        if (securityOptions == null || securityOptions.PolicyRequirements.Count == 0)
        {
            return;
        }

        List<string>? matchingPolicies = null;

        foreach (var policyRequirement in securityOptions.PolicyRequirements)
        {
            if (policyRequirement.DocumentOperation.Operation == documentOperation.Operation
                && policyRequirement.DocumentOperation.DocumentType == documentOperation.DocumentType)
            {
                matchingPolicies ??= [];
                matchingPolicies.Add(policyRequirement.Policy);
            }
        }

        if (matchingPolicies == null)
        {
            return;
        }

        if (currentUser?.Identity?.IsAuthenticated != true)
        {
            throw new AuthenticationException("Authentication required to access this resource.");
        }

        foreach (var policy in matchingPolicies)
        {
            var authorizationResult = await _authorizationService.AuthorizeAsync(
                    currentUser,
                    resource: null,
                    policy).ConfigureAwait(false);

            if (!authorizationResult.Succeeded)
            {
                throw new UnauthorizedAccessException("Access denied due to insufficient permissions.");
            }
        }
    }
}
