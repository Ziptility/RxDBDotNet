// src\RxDBDotNet\Extensions\PushPayloadNonNullDataTypeInterceptor.cs

using System;
using System.Collections.Generic;
using System.Linq;
using HotChocolate;
using HotChocolate.Configuration;
using HotChocolate.Types.Descriptors.Definitions;

namespace RxDBDotNet.Extensions;

/// <summary>
///     Ensures that the document list on a replication push payload is always an array, never
///     <see langword="null" />, as required by the RxDB replication protocol.
/// </summary>
/// <remarks>
///     <para>
///         The push field (<c>push{Document}</c>) declares its result as <c>[Document!]!</c> and its resolver
///         always returns a (possibly empty) list. However, HotChocolate's mutation conventions rewrite the
///         field into a payload object (<c>Push{Document}Payload</c>) and, whenever a mapped field error is
///         raised (e.g. <see cref="System.Security.Authentication.AuthenticationException" />,
///         <see cref="UnauthorizedAccessException" />, or a configured custom error type), set the payload's
///         data field to <see langword="null" />. A <see langword="null" /> value violates the RxDB replication
///         protocol and can break protocol-compliant clients expecting a conflict array.
///     </para>
///     <para>
///         This interceptor scopes itself to replication document types registered through
///         <see cref="GraphQLBuilderExtensions.AddReplicatedDocument{TDocument, TSubscriptionResolver}" /> and
///         adds a field middleware to each replication push payload's document list field that coerces a
///         <see langword="null" /> result to an empty array while leaving populated conflict lists and errors
///         untouched.
///     </para>
/// </remarks>
internal sealed class PushPayloadNonNullDataTypeInterceptor : TypeInterceptor
{
    private const string PayloadPrefix = "Push";
    private const string PayloadSuffix = "Payload";
    private const string ErrorsFieldName = "errors";
    private const string RegisteredPayloadsContextKey = "RxDBDotNet.PushPayloadNonNullDataTypeInterceptor.RegisteredPayloads";

    internal static void RegisterDocumentType(ISchemaBuilder schemaBuilder, string graphQLTypeName)
    {
        ArgumentNullException.ThrowIfNull(schemaBuilder);
        ArgumentException.ThrowIfNullOrWhiteSpace(graphQLTypeName);

        var payloadTypeName = PayloadPrefix + graphQLTypeName + PayloadSuffix;

        if (!schemaBuilder.ContextData.TryGetValue(RegisteredPayloadsContextKey, out var existing)
            || existing is not Dictionary<string, string> registeredPayloads)
        {
            registeredPayloads = new Dictionary<string, string>(StringComparer.Ordinal);
            schemaBuilder.ContextData[RegisteredPayloadsContextKey] = registeredPayloads;
        }

        registeredPayloads[payloadTypeName] = graphQLTypeName;
    }

    public override void OnBeforeCompleteType(ITypeCompletionContext completionContext, DefinitionBase definition)
    {
        if (definition is not ObjectTypeDefinition objectTypeDefinition)
        {
            return;
        }

        if (!completionContext.DescriptorContext.ContextData.TryGetValue(RegisteredPayloadsContextKey, out var existing)
            || existing is not Dictionary<string, string> registeredPayloads)
        {
            return;
        }

        var typeName = objectTypeDefinition.Name;
        if (!registeredPayloads.TryGetValue(typeName, out var documentName))
        {
            return;
        }

        var dataField = FindDocumentListField(objectTypeDefinition, documentName);
        if (dataField is null)
        {
            return;
        }

        dataField.MiddlewareDefinitions.Insert(
            0,
            new FieldMiddlewareDefinition(
                next => async context =>
                {
                    await next(context).ConfigureAwait(false);

                    // Coerce a null document list to an empty array so the RxDB push response stays a valid
                    // array. This only affects mapped error responses; successful and conflict results are preserved.
                    context.Result ??= Array.Empty<object>();
                },
                isRepeatable: false,
                key: $"RxDBDotNet.NonNullPushData.{typeName}"));
    }

    private static ObjectFieldDefinition? FindDocumentListField(
        ObjectTypeDefinition objectTypeDefinition,
        string documentName)
    {
        // Prefer exact lower-first camelCase match (e.g. Workspace -> workspace, LiveDoc -> liveDoc).
        var camelCaseName = char.ToLowerInvariant(documentName[0]) + documentName[1..];
        var exactMatch = objectTypeDefinition.Fields
            .FirstOrDefault(f => string.Equals(f.Name, camelCaseName, StringComparison.Ordinal));

        if (exactMatch is not null)
        {
            return exactMatch;
        }

        // Fall back to case-insensitive match (e.g. acronym names like URLItem -> urlItem) while never
        // matching the mutation convention's errors field.
        return objectTypeDefinition.Fields
            .FirstOrDefault(f => !string.Equals(f.Name, ErrorsFieldName, StringComparison.Ordinal)
                                 && string.Equals(f.Name, documentName, StringComparison.OrdinalIgnoreCase));
    }
}
