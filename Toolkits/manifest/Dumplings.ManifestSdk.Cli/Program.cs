using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using Dumplings.ManifestSdk;

return Protocol.Run(args, Console.OpenStandardInput(), Console.OpenStandardOutput());

internal static class Protocol
{
    private const int ContractVersion = 1;
    private const int MaxInputBytes = 1024 * 1024;
    private const int MaxJsonDepth = 32;
    private static readonly UTF8Encoding Utf8 = new(false, true);
    private static readonly JsonSerializerOptions OutputOptions = new(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    internal static int Run(string[] arguments, Stream input, Stream output)
    {
        (int exitCode, Response response) = CheckRequest(arguments, input);
        JsonSerializer.Serialize(output, response, OutputOptions);
        output.WriteByte((byte)'\n');
        return exitCode;
    }

    private static (int, Response) CheckRequest(string[] arguments, Stream input)
    {
        if (arguments is not ["validate-document-set" or "project-authored-model" or "compact-authored-document-set"])
            return Reject("invalid_command", "");

        byte[] buffer = new byte[MaxInputBytes + 1];
        int length;
        try
        {
            length = input.ReadAtLeast(buffer, buffer.Length, false);
        }
        catch (IOException)
        {
            return Reject("input_error", "");
        }
        if (length > MaxInputBytes)
            return Reject("input_too_large", "");

        JsonDocument request;
        try
        {
            _ = Utf8.GetCharCount(buffer.AsSpan(0, length));
            request = JsonDocument.Parse(buffer.AsMemory(0, length), new JsonDocumentOptions
            {
                MaxDepth = MaxJsonDepth,
                AllowDuplicateProperties = false,
            });
        }
        catch (JsonException)
        {
            return Reject("invalid_json", "");
        }
        catch (DecoderFallbackException)
        {
            return Reject("invalid_json", "");
        }
        catch (InvalidOperationException)
        {
            // Duplicate-key checking decodes escaped names, which can contain an unpaired surrogate.
            return Reject("invalid_json", "");
        }

        using (request)
            return CheckEnvelope(request.RootElement, arguments[0]);
    }

    private static (int, Response) CheckEnvelope(JsonElement request, string command)
    {
        if (request.ValueKind != JsonValueKind.Object)
            return Reject("invalid_request", "");
        if (!request.TryGetProperty("contractVersion", out JsonElement version) ||
            version.ValueKind != JsonValueKind.Number || !version.TryGetInt32(out int number) ||
            number != ContractVersion)
            return Reject("unsupported_contract_version", "/contractVersion");
        if (!request.TryGetProperty("documents", out JsonElement documents) || documents.ValueKind != JsonValueKind.Array)
            return Reject("invalid_request", "/documents");
        if (request.EnumerateObject().Count() != 2)
            return Reject("invalid_request", "");
        if (documents.GetArrayLength() is < 1 or > DocumentSet.MaxDocuments)
            return Reject("document_count_out_of_range", "/documents");

        if (command != "validate-document-set")
        {
            var projection = AuthoredManifest.Project(documents);
            if (projection.Model is not { } model)
                return (1, new(ContractVersion, "invalid_document_set", projection.Diagnostics));
            if (command == "project-authored-model")
                return (0, new(ContractVersion, "valid", projection.Diagnostics, model));
            try
            {
                return (0, new(ContractVersion, "valid", projection.Diagnostics,
                    Documents: AuthoredDocumentWriter.Write(model)));
            }
            catch (ArgumentException)
            {
                return (1, new(ContractVersion, "invalid_document_set", [new("invalid_authored_model", "/documents")]));
            }
        }

        IReadOnlyList<DocumentSetDiagnostic> issues = DocumentSet.Validate(documents);
        return issues.Count == 0
            ? (0, new(ContractVersion, "valid", issues))
            : (1, new(ContractVersion, "invalid_document_set", issues));
    }

    private static (int, Response) Reject(string code, string path) =>
        (2, new(ContractVersion, "invalid_request", [new(code, path)]));

    private sealed record Response(int ContractVersion, string Status, IReadOnlyList<DocumentSetDiagnostic> Diagnostics,
        AuthoredManifest? Model = null, JsonElement? Documents = null);
}
