// SPDX-License-Identifier: MIT
using System.Globalization;
using System.Text.Json;

namespace Dumplings.ManifestSdk;

/// <summary>
/// Projects a parsed <see cref="YamlNode"/> tree into a detached <see cref="JsonElement"/>
/// and an RFC 6901 <see cref="YamlSourceMap"/> using WinGet or YAML 1.2 Core scalar rules.
/// </summary>
internal static class YamlJsonConverter
{
    private static readonly HashSet<string> WinGetIntegerFields = new(StringComparer.Ordinal)
    {
        "InstallerSuccessCodes",
        "InstallerReturnCode",
    };

    private static readonly HashSet<string> WinGetBooleanFields = new(StringComparer.Ordinal)
    {
        "InstallerAbortsTerminal",
        "InstallLocationRequired",
        "RequireExplicitUpgrade",
        "DisplayInstallWarnings",
        "DownloadCommandProhibited",
        "ArchiveBinariesDependOnPath",
    };

    internal static JsonElement? Convert(
        YamlNode root,
        YamlScalarResolutionMode mode,
        out YamlSourceMap sourceMap,
        out IReadOnlyList<YamlDiagnostic> diagnostics)
    {
        Dictionary<string, SourceSpan> valueSpans = new(StringComparer.Ordinal);
        Dictionary<string, SourceSpan> keySpans = new(StringComparer.Ordinal);
        List<YamlDiagnostic> issues = [];

        using MemoryStream stream = new();
        using (Utf8JsonWriter writer = new(stream))
        {
            WriteNode(writer, root, mode, fieldName: null, pointer: "", valueSpans, keySpans, issues);
        }

        sourceMap = new YamlSourceMap(valueSpans, keySpans);
        diagnostics = issues.ToArray();
        if (issues.Count > 0)
            return null;

        using JsonDocument doc = JsonDocument.Parse(stream.ToArray(), new JsonDocumentOptions
        {
            MaxDepth = 128,
            AllowDuplicateProperties = false,
        });
        return doc.RootElement.Clone();
    }

    private static void WriteNode(
        Utf8JsonWriter writer,
        YamlNode node,
        YamlScalarResolutionMode mode,
        string? fieldName,
        string pointer,
        Dictionary<string, SourceSpan> valueSpans,
        Dictionary<string, SourceSpan> keySpans,
        List<YamlDiagnostic> issues)
    {
        valueSpans[pointer] = node.Span;

        switch (node)
        {
            case YamlMappingNode mapping:
                if (mapping.Tag is not (null or "!" or "!!map" or "tag:yaml.org,2002:map"))
                {
                    issues.Add(new YamlDiagnostic(
                        "yaml_invalid_tag",
                        $"Tag '{mapping.Tag}' is not compatible with a mapping node.",
                        mapping.Span,
                        pointer));
                }

                writer.WriteStartObject();
                foreach (YamlMappingEntry entry in mapping.Entries)
                {
                    string childPointer = pointer + "/" + YamlParser.EscapeJsonPointer(entry.Key.Value);
                    keySpans[childPointer] = entry.Key.Span;
                    writer.WritePropertyName(entry.Key.Value);
                    WriteNode(writer, entry.Value, mode, entry.Key.Value, childPointer, valueSpans, keySpans, issues);
                }
                writer.WriteEndObject();
                break;

            case YamlSequenceNode sequence:
                if (sequence.Tag is not (null or "!" or "!!seq" or "tag:yaml.org,2002:seq"))
                {
                    issues.Add(new YamlDiagnostic(
                        "yaml_invalid_tag",
                        $"Tag '{sequence.Tag}' is not compatible with a sequence node.",
                        sequence.Span,
                        pointer));
                }

                writer.WriteStartArray();
                for (int i = 0; i < sequence.Items.Count; i++)
                {
                    string childPointer = FormattableString.Invariant($"{pointer}/{i}");
                    WriteNode(writer, sequence.Items[i], mode, fieldName, childPointer, valueSpans, keySpans, issues);
                }
                writer.WriteEndArray();
                break;

            case YamlScalarNode scalar:
                WriteScalar(writer, scalar, mode, fieldName, pointer, issues);
                break;
        }
    }

    private static void WriteScalar(
        Utf8JsonWriter writer,
        YamlScalarNode scalar,
        YamlScalarResolutionMode mode,
        string? fieldName,
        string pointer,
        List<YamlDiagnostic> issues)
    {
        if (scalar.Tag is { } tag)
        {
            switch (tag)
            {
                case "!":
                case "!!str":
                case "tag:yaml.org,2002:str":
                    writer.WriteStringValue(scalar.Value);
                    return;

                case "!!null":
                case "tag:yaml.org,2002:null":
                    if (scalar.Value.Length == 0 || scalar.Value is "~" or "null" or "Null" or "NULL")
                    {
                        writer.WriteNullValue();
                    }
                    else
                    {
                        issues.Add(new YamlDiagnostic(
                            "yaml_invalid_tag",
                            $"Scalar '{scalar.Value}' is not valid for tag '{tag}'.",
                            scalar.Span,
                            pointer));
                        writer.WriteNullValue();
                    }
                    return;

                case "!!bool":
                case "tag:yaml.org,2002:bool":
                    if (TryParseYamlBoolean(scalar.Value, out bool taggedBool))
                    {
                        writer.WriteBooleanValue(taggedBool);
                    }
                    else
                    {
                        issues.Add(new YamlDiagnostic(
                            "yaml_invalid_tag",
                            $"Scalar '{scalar.Value}' is not a valid YAML 1.2 boolean for tag '{tag}'.",
                            scalar.Span,
                            pointer));
                        writer.WriteStringValue(scalar.Value);
                    }
                    return;

                case "!!int":
                case "tag:yaml.org,2002:int":
                    if (TryParseYamlInteger(scalar.Value, allowOctal: true, out long taggedInt))
                    {
                        writer.WriteNumberValue(taggedInt);
                    }
                    else
                    {
                        issues.Add(new YamlDiagnostic(
                            "yaml_invalid_tag",
                            $"Scalar '{scalar.Value}' is not a valid 64-bit integer for tag '{tag}'.",
                            scalar.Span,
                            pointer));
                        writer.WriteStringValue(scalar.Value);
                    }
                    return;

                case "!!float":
                case "tag:yaml.org,2002:float":
                    if (TryParseYamlFloat(scalar.Value, out decimal taggedDec))
                    {
                        writer.WriteNumberValue(taggedDec);
                    }
                    else
                    {
                        issues.Add(new YamlDiagnostic(
                            "yaml_invalid_tag",
                            $"Scalar '{scalar.Value}' is not a valid finite number for tag '{tag}'.",
                            scalar.Span,
                            pointer));
                        writer.WriteStringValue(scalar.Value);
                    }
                    return;

                default:
                    issues.Add(new YamlDiagnostic(
                        "yaml_invalid_tag",
                        $"Tag '{tag}' is not compatible with a scalar node.",
                        scalar.Span,
                        pointer));
                    writer.WriteStringValue(scalar.Value);
                    return;
            }
        }

        // Quoted and block scalars ALWAYS stay strings (e.g. "1.0", '0123', "true", 'null').
        if (scalar.Style != YamlScalarStyle.Plain)
        {
            writer.WriteStringValue(scalar.Value);
            return;
        }

        // Plain null literals (YAML 1.2 Core Schema §10.3.2).
        if (scalar.Value.Length == 0 || scalar.Value is "~" or "null" or "Null" or "NULL")
        {
            writer.WriteNullValue();
            return;
        }

        if (mode == YamlScalarResolutionMode.WinGetManifest)
        {
            if (fieldName is not null && WinGetBooleanFields.Contains(fieldName))
            {
                if (TryParseYamlBoolean(scalar.Value, out bool parsedBool))
                {
                    writer.WriteBooleanValue(parsedBool);
                    return;
                }
                writer.WriteStringValue(scalar.Value);
                return;
            }

            if (fieldName is not null && WinGetIntegerFields.Contains(fieldName))
            {
                if (TryParseYamlInteger(scalar.Value, allowOctal: false, out long parsedInt))
                {
                    writer.WriteNumberValue(parsedInt);
                    return;
                }
                writer.WriteStringValue(scalar.Value);
                return;
            }

            // All other unquoted WinGet manifest fields retain their exact string spelling
            // (e.g. PackageVersion: 1.0, PackageVersion: 0123, ReleaseDate: 2024-02-29).
            writer.WriteStringValue(scalar.Value);
            return;
        }

        // YAML 1.2 Core Schema mode.
        if (TryParseYamlBoolean(scalar.Value, out bool coreBool))
        {
            writer.WriteBooleanValue(coreBool);
            return;
        }

        if (TryParseYamlInteger(scalar.Value, allowOctal: true, out long coreInt))
        {
            writer.WriteNumberValue(coreInt);
            return;
        }

        if (TryParseYamlFloat(scalar.Value, out decimal coreFloat))
        {
            writer.WriteNumberValue(coreFloat);
            return;
        }

        writer.WriteStringValue(scalar.Value);
    }

    internal static bool TryParseYamlBoolean(string value, out bool result)
    {
        switch (value)
        {
            case "true":
            case "True":
            case "TRUE":
                result = true;
                return true;
            case "false":
            case "False":
            case "FALSE":
                result = false;
                return true;
            default:
                result = false;
                return false;
        }
    }

    internal static bool TryParseYamlInteger(string value, bool allowOctal, out long result)
    {
        result = 0;
        if (string.IsNullOrEmpty(value))
            return false;

        ReadOnlySpan<char> span = value.AsSpan();
        bool negative = false;
        int start = 0;

        if (span[0] == '+')
        {
            start = 1;
        }
        else if (span[0] == '-')
        {
            negative = true;
            start = 1;
        }

        if (start >= span.Length)
            return false;

        ReadOnlySpan<char> body = span[start..];

        // Hexadecimal: [+-]?0x[0-9a-fA-F]+
        if (body.Length >= 3 && body[0] == '0' && body[1] is 'x' or 'X')
        {
            ReadOnlySpan<char> hex = body[2..];
            for (int i = 0; i < hex.Length; i++)
                if (!Uri.IsHexDigit(hex[i]))
                    return false;

            if (!ulong.TryParse(hex, NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out ulong unsignedHex))
                return false;
            return TryApplySign(unsignedHex, negative, out result);
        }

        // YAML 1.2 octal: [+-]?0o[0-7]+
        if (allowOctal && body.Length >= 3 && body[0] == '0' && body[1] is 'o' or 'O')
        {
            ReadOnlySpan<char> oct = body[2..];
            ulong accum = 0;
            for (int i = 0; i < oct.Length; i++)
            {
                char c = oct[i];
                if (c < '0' || c > '7')
                    return false;
                if (accum > (ulong.MaxValue - (ulong)(c - '0')) / 8)
                    return false;
                accum = accum * 8 + (ulong)(c - '0');
            }
            return TryApplySign(accum, negative, out result);
        }

        // Strict ASCII decimal digits only (no whitespace, no underscores, no thousands separators).
        for (int i = 0; i < body.Length; i++)
            if (body[i] < '0' || body[i] > '9')
                return false;

        return long.TryParse(span, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out result);
    }

    private static bool TryApplySign(ulong magnitude, bool negative, out long result)
    {
        if (!negative)
        {
            if (magnitude > (ulong)long.MaxValue)
            {
                result = 0;
                return false;
            }
            result = (long)magnitude;
            return true;
        }

        if (magnitude > (ulong)long.MaxValue + 1UL)
        {
            result = 0;
            return false;
        }
        result = magnitude == (ulong)long.MaxValue + 1UL ? long.MinValue : -(long)magnitude;
        return true;
    }

    internal static bool TryParseYamlFloat(string value, out decimal result)
    {
        result = 0;
        if (string.IsNullOrEmpty(value))
            return false;

        // YAML 1.2 Core Schema float: [-+]?(\.[0-9]+|[0-9]+(\.[0-9]*)?)([eE][-+]?[0-9]+)?
        // Must contain '.' or 'e'/'E' so integers are handled by TryParseYamlInteger.
        int i = 0;
        if (value[i] is '+' or '-')
            i++;
        if (i >= value.Length)
            return false;

        bool sawIntDigit = false;
        bool sawDot = false;
        bool sawFracDigit = false;
        bool sawExp = false;

        while (i < value.Length && value[i] is >= '0' and <= '9')
        {
            sawIntDigit = true;
            i++;
        }

        if (i < value.Length && value[i] == '.')
        {
            sawDot = true;
            i++;
            while (i < value.Length && value[i] is >= '0' and <= '9')
            {
                sawFracDigit = true;
                i++;
            }
        }

        if (!sawIntDigit && !sawFracDigit)
            return false;

        if (i < value.Length && value[i] is 'e' or 'E')
        {
            sawExp = true;
            i++;
            if (i < value.Length && value[i] is '+' or '-')
                i++;
            int expDigits = 0;
            while (i < value.Length && value[i] is >= '0' and <= '9')
            {
                expDigits++;
                i++;
            }
            if (expDigits == 0)
                return false;
        }

        if (i != value.Length || (!sawDot && !sawExp))
            return false;

        return decimal.TryParse(value, NumberStyles.AllowLeadingSign | NumberStyles.AllowDecimalPoint | NumberStyles.AllowExponent, CultureInfo.InvariantCulture, out result);
    }
}
