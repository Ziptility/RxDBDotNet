// tests\RxDBDotNet.TestModelGenerator\GraphQlClientFactory.cs

using System;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using GraphQlClientGenerator;
using Newtonsoft.Json;

namespace RxDBDotNet.TestModelGenerator;

public static class GraphQlClientFactory
{
    private static readonly Regex DateTimeOffsetReverseMapping = new(
        """\{\s*typeof\(DateTimeOffset\),\s*"(?<scalar>[^"]+)"\s*\}""",
        RegexOptions.CultureInvariant);
    /// <summary>
    ///     Generates the GraphQL client based on the latest schema from the live docs.
    ///     This generated class will be used the next time the code compiles and the tests are run.
    /// </summary>
    /// <param name="httpClient">The test HttpClient</param>
    public static async Task GenerateLiveDocsGraphQLClientAsync(this HttpClient httpClient)
    {
        try
        {
            ArgumentNullException.ThrowIfNull(httpClient);

            using var requestContent = new StringContent(JsonConvert.SerializeObject(new
            {
                query = IntrospectionQuery.Text,
            }), Encoding.UTF8, "application/json");

            var schemaResponse = await httpClient.PostAsync("/graphql", requestContent);
            var schemaString = await schemaResponse.Content.ReadAsStringAsync();
            var schema = GraphQlGenerator.DeserializeGraphQlSchema(schemaString);

            var config = new GraphQlGeneratorConfiguration
            {
                GeneratePartialClasses = true,
                EnumValueNaming = EnumValueNamingOption.CSharp,
                ScalarFieldTypeMappingProvider = new ScalarFieldTypeMappingProvider(),
                ClassSuffix = "Gql",
                CSharpVersion = CSharpVersion.NewestWithNullableReferences,
                DataClassMemberNullability = DataClassMemberNullability.DefinedBySchema,
                FileScopedNamespaces = true,
                TargetNamespace = "RxDBDotNet.Tests.Model",
            };

            var generator = new GraphQlGenerator(config);
            var csharpCode = generator.GenerateFullClientCSharpFile(schema);

            // Split the generated code into lines with deterministic CRLF output matching the tracked file
            // so building on macOS, Linux, or Windows never dirties the working tree with line-ending churn.
            var normalizedCode = csharpCode.Replace("\r\n", "\n", StringComparison.Ordinal);
            var lines = normalizedCode.Split('\n').ToList();

            // Insert the pragma warning disable line
            // since the GraphQlClientGenerator library does not correctly handle nullable reference types
            lines.Insert(1, "#pragma warning disable 8618");

            // Join the lines back into a single string
            var modifiedCsharpCode = string.Join("\r\n", lines);

            modifiedCsharpCode = NormalizeDateTimeOffsetReverseMapping(modifiedCsharpCode);

            await File.WriteAllTextAsync("./Model/GraphQLTestModel.cs", modifiedCsharpCode);
        }
        catch (Exception e)
        {
            Console.WriteLine(e);
            throw;
        }
    }

    private static string NormalizeDateTimeOffsetReverseMapping(string generatedCode)
    {
        var matches = DateTimeOffsetReverseMapping.Matches(generatedCode);
        if (matches.Count != 1)
        {
            throw new InvalidOperationException(
                $"Expected exactly one DateTimeOffset reverse mapping in the generated GraphQL client, but found {matches.Count}.");
        }

        var scalarName = matches[0].Groups["scalar"].Value;
        if (scalarName is not (nameof(DateTime) or "ReplicationCheckpointDateTime"))
        {
            throw new InvalidOperationException(
                $"Expected DateTimeOffset to map to DateTime or ReplicationCheckpointDateTime, but found {scalarName}.");
        }

        // Both timestamp scalars map to DateTimeOffset in the generated client. Keep DateTime as the
        // default scalar for standalone query parameters; checkpoint inputs live inside input objects
        // and do not depend on this reverse mapping.
        return DateTimeOffsetReverseMapping.Replace(
            generatedCode,
            """{ typeof(DateTimeOffset), "DateTime" }""",
            1);
    }
}
