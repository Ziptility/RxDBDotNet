// src\RxDBDotNet\Extensions\PushPayloadNonNullDataTypeInterceptor.cs

using System;
using System.Collections.Generic;
using System.Diagnostics.CodeAnalysis;
using System.Linq;
using HotChocolate.Configuration;
using HotChocolate.Language;
using HotChocolate.Types;
using HotChocolate.Types.Descriptors;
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
///         field into a payload object (for example <c>Push{Document}Payload</c>) and, whenever a mapped field
///         error is raised (e.g. <see cref="System.Security.Authentication.AuthenticationException" />,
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
[SuppressMessage(
    "Performance",
    "CA1812:Avoid uninstantiated internal classes",
    Justification = "Instantiated by HotChocolate via TryAddTypeInterceptor<T>().")]
internal sealed class PushPayloadNonNullDataTypeInterceptor : TypeInterceptor
{
    private const string PushMutationFieldContextKey = "RxDBDotNet.PushPayloadNonNullDataTypeInterceptor.IsPushMutation";

    private readonly List<(ObjectFieldDefinition Field, string DataFieldName)> _pushMutationFields = [];
    private readonly Dictionary<string, string> _payloadDataFields = new(StringComparer.Ordinal);

    internal static void MarkPushMutationField(IObjectFieldDescriptor field)
    {
        ArgumentNullException.ThrowIfNull(field);
        field.Extend().OnBeforeCreate(definition => definition.ContextData[PushMutationFieldContextKey] = true);
    }

    public override void OnBeforeCompleteMutationField(
        ITypeCompletionContext completionContext,
        ObjectFieldDefinition mutationField)
    {
        if (!mutationField.ContextData.ContainsKey(PushMutationFieldContextKey)
            || mutationField.Type is null
            || !completionContext.TryGetType<IType>(mutationField.Type, out var fieldType))
        {
            return;
        }

        var documentTypeName = fieldType.NamedType().Name;
        var dataFieldName = completionContext.DescriptorContext.Naming.FormatFieldName(documentTypeName);
        _pushMutationFields.Add((mutationField, dataFieldName));
    }

    public override void OnBeforeCompleteTypes()
    {
        foreach (var (field, dataFieldName) in _pushMutationFields)
        {
            if (field.Type is SyntaxTypeReference syntaxTypeReference)
            {
                var payloadTypeName = syntaxTypeReference.Type.NamedType().Name.Value;
                _payloadDataFields[payloadTypeName] = dataFieldName;
            }
        }

        _pushMutationFields.Clear();
    }

    public override void OnBeforeCompleteType(ITypeCompletionContext completionContext, DefinitionBase definition)
    {
        if (definition is not ObjectTypeDefinition objectTypeDefinition)
        {
            return;
        }

        var typeName = objectTypeDefinition.Name;
        if (!_payloadDataFields.TryGetValue(typeName, out var dataFieldName))
        {
            return;
        }

        var dataField = objectTypeDefinition.Fields.FirstOrDefault(
            f => !f.IsIntrospectionField && string.Equals(f.Name, dataFieldName, StringComparison.Ordinal));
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
}
