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
        if (arguments.Length == 0)
            return Reject("invalid_command", "");

        string command = arguments[0];
        if (command is "parse-yaml" or "validate-yaml" or "project-yaml-model" or "compact-yaml-document-set")
            return RunYamlCommand(command, arguments.AsSpan(1), input);

        if (arguments is not ["validate-document-set" or "project-authored-model" or "compact-authored-document-set"])
            return Reject("invalid_command", "");

        if (!TryReadInputBytes(input, out byte[]? buffer, out int length, out (int, Response) readFailure))
            return readFailure;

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
            return CheckEnvelope(request.RootElement, command);
    }

    private static (int, Response) RunYamlCommand(string command, ReadOnlySpan<string> rest, Stream input)
    {
        string? pathArg = null;
        string? fileLabel = null;
        YamlScalarResolutionMode scalarMode = YamlScalarResolutionMode.WinGetManifest;

        for (int i = 0; i < rest.Length; i++)
        {
            string arg = rest[i];
            if (arg == "--file")
            {
                if (i + 1 >= rest.Length || fileLabel is not null)
                    return Reject("invalid_command", "");
                fileLabel = rest[++i];
            }
            else if (arg == "--mode")
            {
                if (i + 1 >= rest.Length)
                    return Reject("invalid_command", "");
                string modeName = rest[++i];
                if (string.Equals(modeName, "winget", StringComparison.OrdinalIgnoreCase))
                    scalarMode = YamlScalarResolutionMode.WinGetManifest;
                else if (string.Equals(modeName, "core", StringComparison.OrdinalIgnoreCase))
                    scalarMode = YamlScalarResolutionMode.YamlCore;
                else
                    return Reject("invalid_command", "");
            }
            else if (arg.StartsWith("--", StringComparison.Ordinal) || pathArg is not null)
            {
                return Reject("invalid_command", "");
            }
            else
            {
                pathArg = arg;
            }
        }

        if (command != "parse-yaml" && scalarMode != YamlScalarResolutionMode.WinGetManifest)
            return Reject("invalid_command", "");

        YamlParserOptions parserOptions = YamlParserOptions.ManifestDefault with
        {
            MaxBytes = MaxInputBytes,
            MaxDepth = MaxJsonDepth,
            ScalarMode = scalarMode,
        };

        YamlManifestDocumentSetResult loaded;
        if (pathArg is not null)
        {
            loaded = ManifestYamlLoader.ParsePath(pathArg, parserOptions);
        }
        else
        {
            if (!TryReadInputBytes(input, out byte[]? buffer, out int length, out (int, Response) readFailure))
                return readFailure;

            loaded = ManifestYamlLoader.ParseDocuments(
                [new YamlDocumentInput(fileLabel ?? "<stdin>", Bytes: buffer![..length])],
                parserOptions);
        }

        if (!loaded.IsParsed)
        {
            CliDiagnostic[] yamlDiags = loaded.ParseDiagnostics.Select(FromYamlDiagnostic).ToArray();
            bool isRequestLevel = loaded.ParseDiagnostics.All(d =>
                d.Code is "yaml_input_too_large" or "yaml_io_error" or "yaml_directory_error" or "document_count_out_of_range");
            if (isRequestLevel)
                return (2, new Response(ContractVersion, "invalid_request", yamlDiags));
            return (1, new Response(ContractVersion, "invalid_yaml", yamlDiags));
        }

        if (command == "parse-yaml")
        {
            FileMetadata[] files = loaded.Documents.Select(doc =>
                new FileMetadata(doc.FilePath, doc.SchemaHeader, doc.SchemaHeaderLine, doc.DetectedEncoding)).ToArray();
            return (0, new Response(ContractVersion, "valid", [], Documents: loaded.DocumentsJson, Files: files));
        }

        if (command == "validate-yaml")
        {
            IReadOnlyList<LocatedDocumentSetDiagnostic> issues = loaded.ValidateDocumentSet();
            CliDiagnostic[] diags = issues.Select(FromLocatedDiagnostic).ToArray();
            return diags.Length == 0
                ? (0, new Response(ContractVersion, "valid", diags))
                : (1, new Response(ContractVersion, "invalid_document_set", diags));
        }

        YamlAuthoredManifestProjection projection = loaded.ProjectAuthoredModel();
        if (projection.Model is not { } model)
            return (1, new Response(ContractVersion, "invalid_document_set", projection.Diagnostics.Select(FromLocatedDiagnostic).ToArray()));

        if (command == "project-yaml-model")
            return (0, new Response(ContractVersion, "valid", [], Model: model));

        try
        {
            return (0, new Response(ContractVersion, "valid", [], Documents: AuthoredDocumentWriter.Write(model)));
        }
        catch (ArgumentException)
        {
            return (1, new Response(ContractVersion, "invalid_document_set", [new CliDiagnostic("invalid_authored_model", "/documents")]));
        }
    }

    private static bool TryReadInputBytes(Stream input, out byte[]? buffer, out int length, out (int, Response) failure)
    {
        buffer = new byte[MaxInputBytes + 1];
        try
        {
            length = input.ReadAtLeast(buffer, buffer.Length, false);
        }
        catch (IOException)
        {
            length = 0;
            failure = Reject("input_error", "");
            return false;
        }

        if (length > MaxInputBytes)
        {
            failure = Reject("input_too_large", "");
            return false;
        }

        failure = default;
        return true;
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
                return (1, new(ContractVersion, "invalid_document_set", projection.Diagnostics.Select(FromDocumentSetDiagnostic).ToArray()));
            if (command == "project-authored-model")
                return (0, new(ContractVersion, "valid", projection.Diagnostics.Select(FromDocumentSetDiagnostic).ToArray(), model));
            try
            {
                return (0, new(ContractVersion, "valid", projection.Diagnostics.Select(FromDocumentSetDiagnostic).ToArray(),
                    Documents: AuthoredDocumentWriter.Write(model)));
            }
            catch (ArgumentException)
            {
                return (1, new(ContractVersion, "invalid_document_set", [new("invalid_authored_model", "/documents")]));
            }
        }

        IReadOnlyList<DocumentSetDiagnostic> issues = DocumentSet.Validate(documents);
        CliDiagnostic[] mapped = issues.Select(FromDocumentSetDiagnostic).ToArray();
        return mapped.Length == 0
            ? (0, new(ContractVersion, "valid", mapped))
            : (1, new(ContractVersion, "invalid_document_set", mapped));
    }

    private static CliDiagnostic FromDocumentSetDiagnostic(DocumentSetDiagnostic d) =>
        new(d.Code, d.Path, d.RelatedPath, d.DocumentType);

    private static CliDiagnostic FromLocatedDiagnostic(LocatedDocumentSetDiagnostic d) =>
        new(d.Code, d.Path, d.RelatedPath, d.DocumentType, Span: d.Span, RelatedSpan: d.RelatedSpan);

    private static CliDiagnostic FromYamlDiagnostic(YamlDiagnostic d) =>
        new(d.Code, d.Path, d.RelatedPath, Message: d.Message, Span: d.Span, RelatedSpan: d.RelatedSpan);

    private static (int, Response) Reject(string code, string path) =>
        (2, new(ContractVersion, "invalid_request", [new(code, path)]));

    private sealed record CliDiagnostic(
        string Code,
        string Path,
        string? RelatedPath = null,
        string? DocumentType = null,
        string? Message = null,
        SourceSpan? Span = null,
        SourceSpan? RelatedSpan = null);

    private sealed record FileMetadata(
        string? FilePath,
        string? SchemaHeader,
        int? SchemaHeaderLine,
        string? Encoding);

    private sealed record Response(
        int ContractVersion,
        string Status,
        IReadOnlyList<CliDiagnostic> Diagnostics,
        AuthoredManifest? Model = null,
        JsonElement? Documents = null,
        IReadOnlyList<FileMetadata>? Files = null);
}
