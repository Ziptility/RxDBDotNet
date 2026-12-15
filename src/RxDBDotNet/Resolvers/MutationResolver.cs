// src\RxDBDotNet\Resolvers\MutationResolver.cs

using System;
using System.Collections.Generic;
using System.Security.Claims;
using System.Threading;
using System.Threading.Tasks;
using RxDBDotNet.Configuration;
using RxDBDotNet.Diagnostics;
using RxDBDotNet.Documents;
using RxDBDotNet.Models;
using RxDBDotNet.Security;
using RxDBDotNet.Services;

namespace RxDBDotNet.Resolvers;

/// <summary>
///     Represents a GraphQL mutation resolver for pushing documents.
///     This class implements the server-side logic for the 'push' operation in the RxDB replication protocol.
/// </summary>
/// <typeparam name="TDocument">The type of document being replicated, which must implement IReplicatedDocument.</typeparam>
/// <remarks>
///     Note that this class must not use constructor injection per:
///     https://chillicream.com/docs/hotchocolate/v13/server/dependency-injection#constructor-injection
/// </remarks>
public sealed class MutationResolver<TDocument> where TDocument : class, IReplicatedDocument
{
    /// <summary>
    ///     Pushes a set of documents to the server and detects any conflicts.
    /// </summary>
    /// <param name="documents">The list of documents to push, including their assumed master state.</param>
    /// <param name="documentService">The document service to be used for data access.</param>
    /// <param name="currentUser">Provides access to the current user.</param>
    /// <param name="securityOptions">A collection of authorization requirements to be checked.</param>
    /// <param name="authorizationHelper">The service used for authorization checks.</param>
    /// <param name="cancellationToken">A cancellation token that can be used to cancel the work.</param>
    /// <returns>A task representing the asynchronous operation, with a result of any conflicting documents.</returns>
#pragma warning disable CA1822 // disable Mark members as static since this is a class instantiated by DI
    internal async Task<List<TDocument>> PushDocumentsAsync(
        List<DocumentPushRow<TDocument>?>? documents,
        IDocumentService<TDocument> documentService,
        ClaimsPrincipal? currentUser,
        DocumentSecurityOptions<TDocument>? securityOptions,
        AuthorizationHelper? authorizationHelper,
        CancellationToken cancellationToken)
    {
        List<TDocument> result;
        var trackDiagnostics = ReplicationDiagnostics.IsEnabled();
        var previousPushId = trackDiagnostics ? ReplicationDiagnostics.BeginPushScope() : null;
        try
        {
            // Enforce read authorization before reading or disclosing any stored document state.
            // Push conflict responses can return the current server document, so read policies must
            // fail closed before CategorizeDocumentsAsync invokes GetDocumentByIdAsync or early returns.
            await AuthorizeOperationAsync(authorizationHelper, currentUser, securityOptions, Operation.Read)
                .ConfigureAwait(false);

            // Early return if no documents are provided.
            // This is an optimization to avoid unnecessary processing.
            if (documents == null || documents.Count == 0)
            {
                result = [];
            }
            else
            {
                try
                {
                    result = await ExecutePushWithFallbackAsync(
                            documents,
                            documentService,
                            currentUser,
                            securityOptions,
                            authorizationHelper,
                            cancellationToken)
                        .ConfigureAwait(false);
                }
                catch (DocumentConcurrencyException ex)
                {
                    var resolvedConflicts = await ResolveConcurrencyConflictsAsync(documents, documentService, ex, cancellationToken)
                        .ConfigureAwait(false);
                    if (resolvedConflicts.Count == 0)
                    {
                        // Never return an empty conflict list after a rolled-back concurrency failure,
                        // because RxDB interprets an empty array as a committed write.
                        throw;
                    }

                    EmitPushConcurrencyConflict(currentUser, ex, resolvedConflicts);
                    result = resolvedConflicts;
                }
            }
        }
        finally
        {
            if (trackDiagnostics)
            {
                ReplicationDiagnostics.EndPushScope(previousPushId);
            }
        }

        return result;
    }

    private static async Task<List<TDocument>> ExecutePushWithFallbackAsync(
        List<DocumentPushRow<TDocument>?> documents,
        IDocumentService<TDocument> documentService,
        ClaimsPrincipal? currentUser,
        DocumentSecurityOptions<TDocument>? securityOptions,
        AuthorizationHelper? authorizationHelper,
        CancellationToken cancellationToken)
    {
        List<TDocument>? savedCreates = null;
        List<TDocument>? savedUpdates = null;
        var pushActionInvoked = false;

        void RecordSavedBatch(List<TDocument> creates, List<TDocument> updates)
        {
            savedCreates = creates;
            savedUpdates = updates;
        }

        Task<List<TDocument>> RunWorkflowAsync(CancellationToken ct)
        {
            savedCreates = null;
            savedUpdates = null;
            return ExecutePushWorkflowAsync(
                documents,
                documentService,
                currentUser,
                securityOptions,
                authorizationHelper,
                RecordSavedBatch,
                ct);
        }

        var conflicts = await documentService.ExecutePushAsync(
                ct =>
                {
                    pushActionInvoked = true;
                    return RunWorkflowAsync(ct);
                },
                cancellationToken)
            .ConfigureAwait(false);

        if (conflicts is null && !pushActionInvoked)
        {
            // Loose mocking frameworks (for example Moq with CallBase = false) stub default interface
            // methods to return null without invoking pushAction. Fall back directly to preserve compatibility.
            conflicts = await RunWorkflowAsync(cancellationToken)
                .ConfigureAwait(false);
        }

        if (savedCreates is not null)
        {
            EmitPushCommitted(currentUser, savedCreates, savedUpdates!);
        }

        return conflicts!;
    }

    private static async Task<List<TDocument>> ExecutePushWorkflowAsync(
        List<DocumentPushRow<TDocument>?> documents,
        IDocumentService<TDocument> documentService,
        ClaimsPrincipal? currentUser,
        DocumentSecurityOptions<TDocument>? securityOptions,
        AuthorizationHelper? authorizationHelper,
        Action<List<TDocument>, List<TDocument>> onBatchSaved,
        CancellationToken cancellationToken)
    {
        // Step 1: Categorize documents and detect conflicts
        // This aligns with the RxDB protocol's requirement to detect conflicts before applying changes
        var (conflicts, updates, creates) = await CategorizeDocumentsAsync(documents, documentService, cancellationToken)
            .ConfigureAwait(false);
        EmitPushCategorized(currentUser, documents, conflicts, creates, updates);

        // Step 2: Apply changes only if there are no initial conflicts
        // This ensures atomicity of operations as per the RxDB protocol
        if (conflicts.Count == 0)
        {
            var applyConflicts = await ApplyChangesAsync(creates, updates, documentService, authorizationHelper,
                    currentUser, securityOptions, onBatchSaved, cancellationToken)
                .ConfigureAwait(false);

            conflicts.AddRange(applyConflicts);
        }

        // Step 3: Return all conflicts
        // This allows the client to handle conflicts according to the RxDB protocol
        return conflicts;
    }

    private static async Task<List<TDocument>> ResolveConcurrencyConflictsAsync(
        List<DocumentPushRow<TDocument>?> documents,
        IDocumentService<TDocument> documentService,
        DocumentConcurrencyException concurrencyException,
        CancellationToken cancellationToken)
    {
        var (conflicts, _, _) = await CategorizeDocumentsAsync(documents, documentService, cancellationToken)
            .ConfigureAwait(false);

        if (conflicts.Count > 0)
        {
            return conflicts;
        }

        if (concurrencyException.ConflictingDocumentIds.Count > 0)
        {
            foreach (var documentId in concurrencyException.ConflictingDocumentIds)
            {
                var currentDocument = await documentService.GetDocumentByIdAsync(documentId, cancellationToken)
                    .ConfigureAwait(false);
                if (currentDocument != null)
                {
                    conflicts.Add(currentDocument);
                }
            }

            return conflicts;
        }

        var seenIds = new HashSet<Guid>();

        foreach (var row in documents)
        {
            if (row == null)
            {
                continue;
            }

            var documentId = row.NewDocumentState.Id;
            if (!seenIds.Add(documentId))
            {
                continue;
            }

            var currentDocument = await documentService.GetDocumentByIdAsync(documentId, cancellationToken)
                .ConfigureAwait(false);
            if (currentDocument != null)
            {
                conflicts.Add(currentDocument);
            }
        }

        return conflicts;
    }

    /// <summary>
    ///     Categorizes the incoming documents into conflicts, updates, and new creates.
    ///     This method aligns with the RxDB protocol's requirement to detect conflicts before applying changes.
    /// </summary>
    /// <param name="documents">The list of documents to categorize.</param>
    /// <param name="service">The document service to be used for data access.</param>
    /// <param name="cancellationToken">A cancellation token that can be used to cancel the work.</param>
    /// <returns>A tuple containing lists of conflicting, updated, and new documents.</returns>
    private static async Task<(List<TDocument> Conflicts, List<TDocument> Updates, List<TDocument> Creates)> CategorizeDocumentsAsync(
        List<DocumentPushRow<TDocument>?> documents,
        IDocumentService<TDocument> service,
        CancellationToken cancellationToken)
    {
        var conflicts = new List<TDocument>();
        var updates = new List<TDocument>();
        var creates = new List<TDocument>();

        // Iterate through each document to categorize it
        foreach (var document in documents)
        {
            if (document == null)
            {
                continue;
            }

            // Fetch the current state of the document from the service
            // This is crucial for detecting conflicts as per the RxDB protocol
            var existing = await service.GetDocumentByIdAsync(document.NewDocumentState.Id, cancellationToken)
                .ConfigureAwait(false);

            if (existing != null)
            {
                // Document exists in the service, handle potential conflicts
                HandleExistingDocument(document, existing, conflicts, updates,
                    service);
            }
            else
            {
                // Document doesn't exist in the service, handle as a new document
                HandleNewDocument(document, conflicts, creates);
            }
        }

        return (conflicts, updates, creates);
    }

    /// <summary>
    ///     Handles the categorization of an existing document.
    ///     This method implements the conflict detection mechanism as per the RxDB protocol.
    /// </summary>
    /// <param name="document">The document push row containing the new state and assumed master state.</param>
    /// <param name="existing">The existing document in the service.</param>
    /// <param name="conflicts">The list to add conflicting documents to.</param>
    /// <param name="updates">The list to add documents that need updating to.</param>
    /// <param name="service">The document service to be used for data access.</param>
    private static void HandleExistingDocument(
        DocumentPushRow<TDocument> document,
        TDocument existing,
        List<TDocument> conflicts,
        List<TDocument> updates,
        IDocumentService<TDocument> service)
    {
        // Check if the assumed master state matches the current state in the service
        // This is a key part of the RxDB conflict detection mechanism
        if (document.AssumedMasterState == null || !service.AreDocumentsEqual(existing, document.AssumedMasterState))
        {
            // Conflict detected: The document has been modified since the client's last sync
            conflicts.Add(existing);
        }
        else
        {
            // No conflict: The document can be updated
            updates.Add(document.NewDocumentState);
        }
    }

    /// <summary>
    ///     Handles the categorization of a new document.
    ///     This method deals with edge cases where the client might be out of sync.
    /// </summary>
    /// <param name="document">The document push row containing the new state and assumed master state.</param>
    /// <param name="conflicts">The list to add conflicting documents to.</param>
    /// <param name="creates">The list to add new documents to.</param>
    private static void HandleNewDocument(
        DocumentPushRow<TDocument> document,
        List<TDocument> conflicts,
        List<TDocument> creates)
    {
        if (document.AssumedMasterState == null)
        {
            // Document doesn't exist and client doesn't assume it does: This is a new document
            creates.Add(document.NewDocumentState);
        }
        else
        {
            // Conflict: Client assumes a state for a non-existent document
            // This handles edge cases where the client might be out of sync
            conflicts.Add(document.AssumedMasterState);
        }
    }

    /// <summary>
    ///     Applies the changes to the service, including creating new documents and updating existing ones.
    ///     This method ensures atomicity of operations as per the RxDB protocol.
    /// </summary>
    /// <param name="creates">The list of new documents to create.</param>
    /// <param name="updates">The list of existing documents to update.</param>
    /// <param name="documentService">The document service to be used for data access.</param>
    /// <param name="authorizationHelper">The service used for authorization checks.</param>
    /// <param name="currentUser">Provides access to the current user.</param>
    /// <param name="securityOptions">A collection of authorization requirements to be checked.</param>
    /// <param name="onBatchSaved">Callback invoked after changes are saved to record the saved creates and updates.</param>
    /// <param name="cancellationToken">A cancellation token that can be used to cancel the work.</param>
    /// <returns>A list of documents that are considered conflicting if an error occurs during the process.</returns>
    private static async Task<List<TDocument>> ApplyChangesAsync(
        List<TDocument> creates,
        List<TDocument> updates,
        IDocumentService<TDocument> documentService,
        AuthorizationHelper? authorizationHelper,
        ClaimsPrincipal? currentUser,
        DocumentSecurityOptions<TDocument>? securityOptions,
        Action<List<TDocument>, List<TDocument>> onBatchSaved,
        CancellationToken cancellationToken)
    {
        if (creates.Count == 0 && updates.Count == 0)
        {
            return [];
        }

        // Authorize every write operation required by the batch upfront before invoking any
        // mutating IDocumentService method so mixed batches cannot perform partial writes.
        await AuthorizeBatchWritesAsync(creates, updates, authorizationHelper, currentUser, securityOptions)
            .ConfigureAwait(false);

        // Create new documents
        foreach (var create in creates)
        {
            // Set the server timestamp to ensure data integrity and security
            // This overrides any client-provided timestamp, as client-side clocks cannot be trusted
            // It's crucial for maintaining a reliable timeline of document changes and preventing potential exploits
            create.UpdatedAt = DateTimeOffset.UtcNow;
            await documentService.CreateDocumentAsync(create, cancellationToken)
                .ConfigureAwait(false);
        }

        // Update existing documents
        foreach (var update in updates)
        {
            await HandleDocumentUpdateAsync(update, documentService, cancellationToken)
                .ConfigureAwait(false);
        }

        EmitPushApplied(currentUser, creates, updates);

        // Commit all changes in a single transaction
        // This ensures atomicity of the entire operation, a key requirement of the RxDB protocol
        await documentService.SaveChangesAsync(cancellationToken)
            .ConfigureAwait(false);

        onBatchSaved(creates, updates);

        // If we reach here, all changes were applied successfully
        return [];
    }

    private static async Task AuthorizeBatchWritesAsync(
        List<TDocument> creates,
        List<TDocument> updates,
        AuthorizationHelper? authorizationHelper,
        ClaimsPrincipal? currentUser,
        DocumentSecurityOptions<TDocument>? securityOptions)
    {
        if (creates.Count > 0)
        {
            await AuthorizeOperationAsync(authorizationHelper, currentUser, securityOptions, Operation.Create)
                .ConfigureAwait(false);
        }

        var requiresUpdate = false;
        var requiresDelete = false;

        foreach (var update in updates)
        {
            if (update.IsDeleted)
            {
                requiresDelete = true;
            }
            else
            {
                requiresUpdate = true;
            }

            if (requiresUpdate && requiresDelete)
            {
                break;
            }
        }

        if (requiresUpdate)
        {
            await AuthorizeOperationAsync(authorizationHelper, currentUser, securityOptions, Operation.Update)
                .ConfigureAwait(false);
        }

        if (requiresDelete)
        {
            await AuthorizeOperationAsync(authorizationHelper, currentUser, securityOptions, Operation.Delete)
                .ConfigureAwait(false);
        }
    }

    /// <summary>
    ///     Handles the update of a single document, including soft deletes as per RxDB protocol.
    /// </summary>
    /// <param name="update">The document to update.</param>
    /// <param name="service">The document service to be used for data access.</param>
    /// <param name="cancellationToken">A cancellation token that can be used to cancel the work.</param>
    private static Task<TDocument> HandleDocumentUpdateAsync(
        TDocument update,
        IDocumentService<TDocument> service,
        CancellationToken cancellationToken)
    {
        // Set the server timestamp for updates
        // This is a critical security measure that ensures:
        // 1. The integrity of the document's timeline is maintained
        // 2. Potential time-based attacks or inconsistencies due to client clock discrepancies are mitigated
        // 3. The server has the authoritative timestamp for all document changes
        update.UpdatedAt = DateTimeOffset.UtcNow;

        return update.IsDeleted
            // Handle soft deletes as per RxDB protocol
            // Documents are never physically deleted, only marked as deleted
            ? service.MarkAsDeletedAsync(update, cancellationToken)
            // Update the existing document
            : service.UpdateDocumentAsync(update, cancellationToken);
    }

    private static async Task AuthorizeOperationAsync(
        AuthorizationHelper? authorizationHelper,
        ClaimsPrincipal? currentUser,
        DocumentSecurityOptions<TDocument>? securityOptions,
        Operation operation)
    {
        if (authorizationHelper == null)
        {
            return;
        }

        var documentOperation = new DocumentOperation
        {
            Operation = operation,
            DocumentType = typeof(TDocument),
        };

        try
        {
            await authorizationHelper.AuthorizeAsync(currentUser, documentOperation, securityOptions)
                .ConfigureAwait(false);
        }
        catch (Exception ex)
        {
            if (ReplicationDiagnostics.IsEnabled(ReplicationDiagnostics.PushAuthorizationFailed))
            {
                ReplicationDiagnostics.Write(
                    ReplicationDiagnostics.PushAuthorizationFailed,
                    new ReplicationPushAuthorizationFailedEvent(
                        typeof(TDocument).Name,
                        ReplicationDiagnostics.CurrentPushId,
                        currentUser,
                        operation,
                        ex.GetType().Name));
            }

            throw;
        }
    }

    private static void EmitPushCategorized(
        ClaimsPrincipal? currentUser,
        List<DocumentPushRow<TDocument>?> documents,
        List<TDocument> conflicts,
        List<TDocument> creates,
        List<TDocument> updates)
    {
        if (ReplicationDiagnostics.IsEnabled(ReplicationDiagnostics.PushCategorized))
        {
            ReplicationDiagnostics.Write(
                ReplicationDiagnostics.PushCategorized,
                new ReplicationPushCategorizedEvent(
                    typeof(TDocument).Name,
                    ReplicationDiagnostics.CurrentPushId,
                    currentUser,
                    ReplicationDiagnostics.CreatePushRowSnapshots(documents),
                    ReplicationDiagnostics.CreateDocumentSnapshots(conflicts),
                    ReplicationDiagnostics.CreateDocumentSnapshots(creates),
                    ReplicationDiagnostics.CreateDocumentSnapshots(updates)));
        }
    }

    private static void EmitPushApplied(
        ClaimsPrincipal? currentUser,
        List<TDocument> creates,
        List<TDocument> updates)
    {
        if (ReplicationDiagnostics.IsEnabled(ReplicationDiagnostics.PushApplied))
        {
            ReplicationDiagnostics.Write(
                ReplicationDiagnostics.PushApplied,
                new ReplicationPushAppliedEvent(
                    typeof(TDocument).Name,
                    ReplicationDiagnostics.CurrentPushId,
                    currentUser,
                    ReplicationDiagnostics.CreateDocumentSnapshots(creates),
                    ReplicationDiagnostics.CreateDocumentSnapshots(updates)));
        }
    }

    private static void EmitPushCommitted(
        ClaimsPrincipal? currentUser,
        List<TDocument> creates,
        List<TDocument> updates)
    {
        if (ReplicationDiagnostics.IsEnabled(ReplicationDiagnostics.PushCommitted))
        {
            ReplicationDiagnostics.Write(
                ReplicationDiagnostics.PushCommitted,
                new ReplicationPushCommittedEvent(
                    typeof(TDocument).Name,
                    ReplicationDiagnostics.CurrentPushId,
                    currentUser,
                    ReplicationDiagnostics.CreateDocumentSnapshots(creates),
                    ReplicationDiagnostics.CreateDocumentSnapshots(updates)));
        }
    }

    private static void EmitPushConcurrencyConflict(
        ClaimsPrincipal? currentUser,
        DocumentConcurrencyException concurrencyException,
        List<TDocument> resolvedConflicts)
    {
        if (ReplicationDiagnostics.IsEnabled(ReplicationDiagnostics.PushConcurrencyConflict))
        {
            ReplicationDiagnostics.Write(
                ReplicationDiagnostics.PushConcurrencyConflict,
                new ReplicationPushConcurrencyConflictEvent(
                    typeof(TDocument).Name,
                    ReplicationDiagnostics.CurrentPushId,
                    currentUser,
                    concurrencyException.ConflictingDocumentIds,
                    ReplicationDiagnostics.CreateDocumentSnapshots(resolvedConflicts)));
        }
    }
}
