// SPDX-License-Identifier: MIT
using System.Text.Json;

namespace Dumplings.ManifestSdk;

/// <summary>An in-memory YAML document input for multi-file manifest parsing.</summary>
public sealed record YamlDocumentInput(string FilePath, string? Text = null, byte[]? Bytes = null);

/// <summary>A single parsed WinGet manifest YAML document with detached JSON projection and source map.</summary>
public sealed record YamlManifestDocument(
    string? FilePath,
    YamlMappingNode? Root,
    JsonElement? Json,
    YamlSourceMap SourceMap,
    string? SchemaHeader,
    int? SchemaHeaderLine,
    string? DetectedEncoding,
    IReadOnlyList<YamlDiagnostic> Diagnostics)
{
    public bool IsValid => Diagnostics.Count == 0 && Json.HasValue;
}

public sealed record YamlAuthoredManifestProjection(
    AuthoredManifest? Model,
    IReadOnlyList<LocatedDocumentSetDiagnostic> Diagnostics);

/// <summary>
/// Result of parsing a single YAML manifest or multi-file manifest directory into the DocumentSet / AuthoredManifest pipeline.
/// </summary>
public sealed class YamlManifestDocumentSetResult
{
    internal YamlManifestDocumentSetResult(
        IReadOnlyList<YamlManifestDocument> documents,
        JsonElement? documentsJson,
        IReadOnlyList<YamlDiagnostic> parseDiagnostics)
    {
        Documents = documents;
        DocumentsJson = documentsJson;
        ParseDiagnostics = parseDiagnostics;
    }

    public IReadOnlyList<YamlManifestDocument> Documents { get; }

    public JsonElement? DocumentsJson { get; }

    public IReadOnlyList<YamlDiagnostic> ParseDiagnostics { get; }

    public bool IsParsed => ParseDiagnostics.Count == 0 && DocumentsJson.HasValue;

    /// <summary>Resolves a DocumentSet JSON Pointer (e.g. "/documents/0/PackageVersion") to its YAML source span.</summary>
    public SourceSpan? ResolveSpan(string? documentSetPointer)
    {
        if (string.IsNullOrEmpty(documentSetPointer) || !documentSetPointer.StartsWith("/documents/", StringComparison.Ordinal))
            return null;

        ReadOnlySpan<char> rest = documentSetPointer.AsSpan("/documents/".Length);
        int slash = rest.IndexOf('/');
        ReadOnlySpan<char> indexText = slash >= 0 ? rest[..slash] : rest;
        if (!int.TryParse(indexText, out int docIndex) || docIndex < 0 || docIndex >= Documents.Count)
            return null;

        string localPointer = slash >= 0 ? rest[slash..].ToString() : "";
        YamlManifestDocument doc = Documents[docIndex];
        return doc.SourceMap.GetSpan(localPointer)
            ?? doc.SourceMap.GetKeySpan(localPointer)
            ?? doc.SourceMap.GetSpan("")
            ?? doc.Root?.Span;
    }

    /// <summary>Runs <see cref="DocumentSet.Validate"/> and attaches YAML source spans to every diagnostic.</summary>
    public IReadOnlyList<LocatedDocumentSetDiagnostic> ValidateDocumentSet()
    {
        if (!DocumentsJson.HasValue)
            throw new InvalidOperationException("Cannot validate document set when YAML parsing failed.");

        IReadOnlyList<DocumentSetDiagnostic> raw = DocumentSet.Validate(DocumentsJson.Value);
        return LocateDiagnostics(raw);
    }

    /// <summary>Runs <see cref="AuthoredManifest.Project"/> and attaches YAML source spans to every diagnostic.</summary>
    public YamlAuthoredManifestProjection ProjectAuthoredModel()
    {
        if (!DocumentsJson.HasValue)
            throw new InvalidOperationException("Cannot project authored model when YAML parsing failed.");

        AuthoredManifestProjection raw = AuthoredManifest.Project(DocumentsJson.Value);
        return new YamlAuthoredManifestProjection(raw.Model, LocateDiagnostics(raw.Diagnostics));
    }

    private IReadOnlyList<LocatedDocumentSetDiagnostic> LocateDiagnostics(IReadOnlyList<DocumentSetDiagnostic> diagnostics)
    {
        if (diagnostics.Count == 0)
            return [];

        LocatedDocumentSetDiagnostic[] located = new LocatedDocumentSetDiagnostic[diagnostics.Count];
        for (int i = 0; i < diagnostics.Count; i++)
        {
            DocumentSetDiagnostic d = diagnostics[i];
            located[i] = new LocatedDocumentSetDiagnostic(
                d.Code,
                d.Path,
                d.RelatedPath,
                d.DocumentType,
                ResolveSpan(d.Path),
                ResolveSpan(d.RelatedPath));
        }
        return located;
    }
}

/// <summary>
/// Parses single YAML manifest documents and multi-file manifest directories directly into the
/// <see cref="DocumentSet"/> and <see cref="AuthoredManifest"/> pipeline with full source spans.
/// </summary>
public static class ManifestYamlLoader
{
    public static YamlManifestDocument ParseDocument(string yaml, string? filePath = null, YamlParserOptions? options = null)
    {
        ArgumentNullException.ThrowIfNull(yaml);
        YamlParserOptions effective = WithManifestDefaults(options);
        YamlParseResult parsed = YamlParser.Parse(yaml, filePath, effective);
        return FinalizeDocument(filePath, parsed, effective.ScalarMode);
    }

    public static YamlManifestDocument ParseDocument(ReadOnlySpan<byte> yamlBytes, string? filePath = null, YamlParserOptions? options = null)
    {
        YamlParserOptions effective = WithManifestDefaults(options);
        YamlParseResult parsed = YamlParser.Parse(yamlBytes, filePath, effective);
        return FinalizeDocument(filePath, parsed, effective.ScalarMode);
    }

    public static YamlManifestDocument ParseDocumentFile(string path, YamlParserOptions? options = null)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(path);
        YamlParserOptions effective = WithManifestDefaults(options);
        YamlParseResult parsed = YamlParser.ParseFile(path, effective);
        return FinalizeDocument(path, parsed, effective.ScalarMode);
    }

    public static YamlManifestDocumentSetResult ParseDocuments(IEnumerable<YamlDocumentInput> inputs, YamlParserOptions? options = null)
    {
        ArgumentNullException.ThrowIfNull(inputs);
        YamlParserOptions effective = WithManifestDefaults(options);

        List<YamlDocumentInput> list = inputs.ToList();
        if (list.Count is < 1 or > DocumentSet.MaxDocuments)
        {
            return new YamlManifestDocumentSetResult(
                [],
                null,
                [new YamlDiagnostic(
                    "document_count_out_of_range",
                    $"Expected between 1 and {DocumentSet.MaxDocuments} YAML documents; found {list.Count}.",
                    new SourceSpan(null, 1, 1, 1, 1),
                    "/documents")]);
        }

        List<YamlManifestDocument> docs = new(list.Count);
        List<YamlDiagnostic> allErrors = [];

        for (int i = 0; i < list.Count; i++)
        {
            YamlDocumentInput input = list[i];
            YamlManifestDocument doc = input.Bytes is not null
                ? ParseDocument(input.Bytes, input.FilePath, effective)
                : ParseDocument(input.Text ?? string.Empty, input.FilePath, effective);
            docs.Add(doc);

            string docPrefix = FormattableString.Invariant($"/documents/{i}");
            foreach (YamlDiagnostic d in doc.Diagnostics)
            {
                allErrors.Add(d with
                {
                    Path = string.IsNullOrEmpty(d.Path) ? docPrefix : docPrefix + d.Path,
                    RelatedPath = string.IsNullOrEmpty(d.RelatedPath) ? d.RelatedPath : docPrefix + d.RelatedPath,
                });
            }
        }

        if (allErrors.Count > 0)
            return new YamlManifestDocumentSetResult(docs.AsReadOnly(), null, allErrors.ToArray());

        JsonElement array = BuildDocumentArray(docs);
        return new YamlManifestDocumentSetResult(docs.AsReadOnly(), array, []);
    }

    public static YamlManifestDocumentSetResult ParsePath(string path, YamlParserOptions? options = null)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(path);
        YamlParserOptions effective = WithManifestDefaults(options);

        if (File.Exists(path))
        {
            YamlManifestDocument doc = ParseDocumentFile(path, effective);
            if (!doc.IsValid)
            {
                YamlDiagnostic[] prefixed = doc.Diagnostics.Select(d => d with
                {
                    Path = string.IsNullOrEmpty(d.Path) ? "/documents/0" : "/documents/0" + d.Path,
                    RelatedPath = string.IsNullOrEmpty(d.RelatedPath) ? d.RelatedPath : "/documents/0" + d.RelatedPath,
                }).ToArray();
                return new YamlManifestDocumentSetResult([doc], null, prefixed);
            }

            return new YamlManifestDocumentSetResult([doc], BuildDocumentArray([doc]), []);
        }

        if (!Directory.Exists(path))
        {
            return new YamlManifestDocumentSetResult(
                [],
                null,
                [new YamlDiagnostic("yaml_io_error", $"Path does not exist: '{path}'.", new SourceSpan(path, 1, 1, 1, 1))]);
        }

        string[] subdirs = Directory.GetDirectories(path);
        if (subdirs.Length > 0)
        {
            Array.Sort(subdirs, StringComparer.Ordinal);
            return new YamlManifestDocumentSetResult(
                [],
                null,
                [new YamlDiagnostic(
                    "yaml_directory_error",
                    $"Subdirectory is not supported in manifest path: '{Path.GetFileName(subdirs[0])}'.",
                    new SourceSpan(subdirs[0], 1, 1, 1, 1))]);
        }

        string[] files = Directory.GetFiles(path)
            .Where(f => Path.GetExtension(f) is ".yaml" or ".yml" ||
                        string.Equals(Path.GetExtension(f), ".yaml", StringComparison.OrdinalIgnoreCase) ||
                        string.Equals(Path.GetExtension(f), ".yml", StringComparison.OrdinalIgnoreCase))
            .OrderBy(f => Path.GetFileName(f), StringComparer.Ordinal)
            .ToArray();

        if (files.Length == 0)
        {
            return new YamlManifestDocumentSetResult(
                [],
                null,
                [new YamlDiagnostic(
                    "yaml_directory_error",
                    $"No YAML manifest files (.yaml or .yml) found in '{path}'.",
                    new SourceSpan(path, 1, 1, 1, 1))]);
        }

        if (files.Length > DocumentSet.MaxDocuments)
        {
            return new YamlManifestDocumentSetResult(
                [],
                null,
                [new YamlDiagnostic(
                    "document_count_out_of_range",
                    $"Directory contains {files.Length} YAML files, exceeding the limit of {DocumentSet.MaxDocuments}.",
                    new SourceSpan(path, 1, 1, 1, 1),
                    "/documents")]);
        }

        List<YamlManifestDocument> docs = new(files.Length);
        List<YamlDiagnostic> allErrors = [];
        for (int i = 0; i < files.Length; i++)
        {
            YamlManifestDocument doc = ParseDocumentFile(files[i], effective);
            docs.Add(doc);

            string docPrefix = FormattableString.Invariant($"/documents/{i}");
            foreach (YamlDiagnostic d in doc.Diagnostics)
            {
                allErrors.Add(d with
                {
                    Path = string.IsNullOrEmpty(d.Path) ? docPrefix : docPrefix + d.Path,
                    RelatedPath = string.IsNullOrEmpty(d.RelatedPath) ? d.RelatedPath : docPrefix + d.RelatedPath,
                });
            }
        }

        if (allErrors.Count > 0)
            return new YamlManifestDocumentSetResult(docs.AsReadOnly(), null, allErrors.ToArray());

        return new YamlManifestDocumentSetResult(docs.AsReadOnly(), BuildDocumentArray(docs), []);
    }

    private static YamlParserOptions WithManifestDefaults(YamlParserOptions? options) =>
        options is null ? YamlParserOptions.ManifestDefault : options with { RequireMappingRoot = true };

    private static YamlManifestDocument FinalizeDocument(string? filePath, YamlParseResult parsed, YamlScalarResolutionMode mode)
    {
        if (!parsed.IsSuccess || parsed.Root is not YamlMappingNode mapping)
        {
            return new YamlManifestDocument(
                filePath,
                null,
                null,
                YamlSourceMap.Empty,
                parsed.SchemaHeader,
                parsed.SchemaHeaderLine,
                parsed.DetectedEncoding,
                parsed.Diagnostics);
        }

        JsonElement? json = YamlJsonConverter.Convert(mapping, mode, out YamlSourceMap sourceMap, out IReadOnlyList<YamlDiagnostic> convIssues);
        if (convIssues.Count > 0 || !json.HasValue)
        {
            return new YamlManifestDocument(
                filePath,
                mapping,
                null,
                sourceMap,
                parsed.SchemaHeader,
                parsed.SchemaHeaderLine,
                parsed.DetectedEncoding,
                convIssues);
        }

        return new YamlManifestDocument(
            filePath,
            mapping,
            json,
            sourceMap,
            parsed.SchemaHeader,
            parsed.SchemaHeaderLine,
            parsed.DetectedEncoding,
            []);
    }

    private static JsonElement BuildDocumentArray(IReadOnlyList<YamlManifestDocument> docs)
    {
        using MemoryStream stream = new();
        using (Utf8JsonWriter writer = new(stream))
        {
            writer.WriteStartArray();
            foreach (YamlManifestDocument doc in docs)
                doc.Json!.Value.WriteTo(writer);
            writer.WriteEndArray();
        }

        using JsonDocument parsed = JsonDocument.Parse(stream.ToArray(), new JsonDocumentOptions
        {
            MaxDepth = 128,
            AllowDuplicateProperties = false,
        });
        return parsed.RootElement.Clone();
    }
}
