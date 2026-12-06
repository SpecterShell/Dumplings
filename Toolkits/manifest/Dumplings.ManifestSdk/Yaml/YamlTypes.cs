// SPDX-License-Identifier: MIT
using System.Collections.ObjectModel;
using System.Text.Json;

namespace Dumplings.ManifestSdk;

/// <summary>1-based inclusive source span in a parsed YAML document.</summary>
public sealed record SourceSpan(
    string? FilePath,
    int StartLine,
    int StartColumn,
    int EndLine,
    int EndColumn);

public enum YamlScalarStyle
{
    Plain,
    SingleQuoted,
    DoubleQuoted,
    Literal,
    Folded,
}

public enum YamlNodeKind
{
    Mapping,
    Sequence,
    Scalar,
}

public enum YamlScalarResolutionMode
{
    /// <summary>
    /// WinGet manifest scalar rules: quoted/block scalars stay strings; plain null literals become null;
    /// only WinGet's typed boolean and integer fields resolve unquoted booleans/integers; all other plain
    /// scalars (including numeric-looking version strings like 1.0 or 0123 and ISO dates) stay strings.
    /// Explicit YAML tags are honored.
    /// </summary>
    WinGetManifest,

    /// <summary>
    /// YAML 1.2 Core Schema scalar resolution: quoted/block scalars stay strings; unquoted null,
    /// boolean, integer, and floating-point literals resolve to typed JSON values.
    /// </summary>
    YamlCore,
}

public sealed record YamlParserOptions(
    int MaxBytes = YamlParserOptions.DefaultMaxBytes,
    int MaxDepth = YamlParserOptions.DefaultMaxDepth,
    int MaxNodes = YamlParserOptions.DefaultMaxNodes,
    int MaxDiagnostics = YamlParserOptions.DefaultMaxDiagnostics,
    bool AllowDuplicateKeys = false,
    bool RequireMappingRoot = false,
    YamlScalarResolutionMode ScalarMode = YamlScalarResolutionMode.WinGetManifest)
{
    public const int DefaultMaxBytes = 1024 * 1024;
    public const int DefaultMaxDepth = 32;
    public const int DefaultMaxNodes = 65_536;
    public const int DefaultMaxDiagnostics = 128;

    public static YamlParserOptions Default { get; } = new();

    public static YamlParserOptions ManifestDefault { get; } = new(RequireMappingRoot: true);
}

public sealed record YamlDiagnostic(
    string Code,
    string Message,
    SourceSpan Span,
    string Path = "",
    SourceSpan? RelatedSpan = null,
    string? RelatedPath = null);

public sealed record LocatedDocumentSetDiagnostic(
    string Code,
    string Path,
    string? RelatedPath = null,
    string? DocumentType = null,
    SourceSpan? Span = null,
    SourceSpan? RelatedSpan = null);

public abstract class YamlNode
{
    protected YamlNode(SourceSpan span, string? tag)
    {
        Span = span;
        Tag = tag;
    }

    public abstract YamlNodeKind Kind { get; }

    public SourceSpan Span { get; }

    public string? Tag { get; }
}

public sealed class YamlScalarNode : YamlNode
{
    public YamlScalarNode(string value, YamlScalarStyle style, SourceSpan span, string? tag = null)
        : base(span, tag)
    {
        Value = value;
        Style = style;
    }

    public override YamlNodeKind Kind => YamlNodeKind.Scalar;

    public string Value { get; }

    public YamlScalarStyle Style { get; }

    public bool IsNullLiteral =>
        Tag is "!!null" or "tag:yaml.org,2002:null" ||
        (Tag is null && Style == YamlScalarStyle.Plain &&
         (Value.Length == 0 || Value is "~" or "null" or "Null" or "NULL"));
}

public sealed record YamlMappingEntry(YamlScalarNode Key, YamlNode Value, SourceSpan Span);

public sealed class YamlMappingNode : YamlNode
{
    private readonly Dictionary<string, YamlMappingEntry> lookup;

    public YamlMappingNode(IReadOnlyList<YamlMappingEntry> entries, SourceSpan span, string? tag = null)
        : base(span, tag)
    {
        Entries = entries;
        lookup = new Dictionary<string, YamlMappingEntry>(entries.Count, StringComparer.Ordinal);
        foreach (YamlMappingEntry entry in entries)
            lookup.TryAdd(entry.Key.Value, entry);
    }

    public override YamlNodeKind Kind => YamlNodeKind.Mapping;

    public IReadOnlyList<YamlMappingEntry> Entries { get; }

    public bool TryGetEntry(string key, out YamlMappingEntry? entry) => lookup.TryGetValue(key, out entry);
}

public sealed class YamlSequenceNode : YamlNode
{
    public YamlSequenceNode(IReadOnlyList<YamlNode> items, SourceSpan span, string? tag = null)
        : base(span, tag)
    {
        Items = items;
    }

    public override YamlNodeKind Kind => YamlNodeKind.Sequence;

    public IReadOnlyList<YamlNode> Items { get; }
}

/// <summary>Maps RFC 6901 JSON Pointers within a document to parsed YAML source spans.</summary>
public sealed class YamlSourceMap
{
    public static YamlSourceMap Empty { get; } = new(
        new Dictionary<string, SourceSpan>(StringComparer.Ordinal),
        new Dictionary<string, SourceSpan>(StringComparer.Ordinal));

    private readonly ReadOnlyDictionary<string, SourceSpan> valueSpans;
    private readonly ReadOnlyDictionary<string, SourceSpan> keySpans;

    internal YamlSourceMap(Dictionary<string, SourceSpan> valueSpans, Dictionary<string, SourceSpan> keySpans)
    {
        this.valueSpans = new ReadOnlyDictionary<string, SourceSpan>(valueSpans);
        this.keySpans = new ReadOnlyDictionary<string, SourceSpan>(keySpans);
    }

    public IReadOnlyDictionary<string, SourceSpan> ValueSpans => valueSpans;

    public IReadOnlyDictionary<string, SourceSpan> KeySpans => keySpans;

    public SourceSpan? GetSpan(string jsonPointer) =>
        valueSpans.TryGetValue(jsonPointer, out SourceSpan? span) ? span : null;

    public SourceSpan? GetKeySpan(string jsonPointer) =>
        keySpans.TryGetValue(jsonPointer, out SourceSpan? span) ? span : null;

    public bool TryGetSpan(string jsonPointer, out SourceSpan? valueSpan, out SourceSpan? keySpan)
    {
        bool hasValue = valueSpans.TryGetValue(jsonPointer, out valueSpan);
        bool hasKey = keySpans.TryGetValue(jsonPointer, out keySpan);
        return hasValue || hasKey;
    }
}

public sealed record YamlParseResult(
    YamlNode? Root,
    IReadOnlyList<YamlDiagnostic> Diagnostics,
    string? SchemaHeader,
    int? SchemaHeaderLine,
    string? DetectedEncoding,
    int NodeCount,
    int MaxDepthReached)
{
    public bool IsSuccess => Diagnostics.Count == 0 && Root is not null;

    public JsonElement? ToJsonElement(
        out YamlSourceMap sourceMap,
        out IReadOnlyList<YamlDiagnostic> conversionDiagnostics,
        YamlScalarResolutionMode mode = YamlScalarResolutionMode.WinGetManifest)
    {
        if (Root is null)
        {
            sourceMap = YamlSourceMap.Empty;
            conversionDiagnostics = [];
            return null;
        }

        return YamlJsonConverter.Convert(Root, mode, out sourceMap, out conversionDiagnostics);
    }
}
