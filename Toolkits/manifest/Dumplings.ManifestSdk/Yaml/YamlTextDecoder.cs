// SPDX-License-Identifier: MIT
using System.Text;

namespace Dumplings.ManifestSdk;

internal static class YamlTextDecoder
{
    private static readonly UTF8Encoding StrictUtf8 = new(encoderShouldEmitUTF8Identifier: false, throwOnInvalidBytes: true);
    private static readonly UnicodeEncoding StrictUtf16Le = new(bigEndian: false, byteOrderMark: false, throwOnInvalidBytes: true);
    private static readonly UnicodeEncoding StrictUtf16Be = new(bigEndian: true, byteOrderMark: false, throwOnInvalidBytes: true);
    private static readonly UTF32Encoding StrictUtf32Le = new(bigEndian: false, byteOrderMark: false, throwOnInvalidCharacters: true);
    private static readonly UTF32Encoding StrictUtf32Be = new(bigEndian: true, byteOrderMark: false, throwOnInvalidCharacters: true);

    internal static bool TryDecodeBytes(
        ReadOnlySpan<byte> bytes,
        string? filePath,
        int maxBytes,
        out string text,
        out string detectedEncoding,
        out YamlDiagnostic? diagnostic)
    {
        text = string.Empty;
        detectedEncoding = "utf-8";
        diagnostic = null;

        if (bytes.Length > maxBytes)
        {
            diagnostic = new YamlDiagnostic(
                "yaml_input_too_large",
                $"YAML input exceeds the maximum allowed size of {maxBytes} bytes.",
                new SourceSpan(filePath, 1, 1, 1, 1));
            return false;
        }

        Encoding encoding;
        int bomLength = 0;

        if (bytes.Length >= 4 && bytes[0] == 0x00 && bytes[1] == 0x00 && bytes[2] == 0xFE && bytes[3] == 0xFF)
        {
            encoding = StrictUtf32Be;
            detectedEncoding = "utf-32be";
            bomLength = 4;
        }
        else if (bytes.Length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xFE && bytes[2] == 0x00 && bytes[3] == 0x00)
        {
            encoding = StrictUtf32Le;
            detectedEncoding = "utf-32le";
            bomLength = 4;
        }
        else if (bytes.Length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF)
        {
            encoding = StrictUtf8;
            detectedEncoding = "utf-8-bom";
            bomLength = 3;
        }
        else if (bytes.Length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF)
        {
            encoding = StrictUtf16Be;
            detectedEncoding = "utf-16be";
            bomLength = 2;
        }
        else if (bytes.Length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE)
        {
            encoding = StrictUtf16Le;
            detectedEncoding = "utf-16le";
            bomLength = 2;
        }
        else if (bytes.Length >= 2 && (bytes.Length % 2) == 0 && bytes[0] == 0x00 && bytes[1] != 0x00)
        {
            encoding = StrictUtf16Be;
            detectedEncoding = "utf-16be";
        }
        else if (bytes.Length >= 2 && (bytes.Length % 2) == 0 && bytes[0] != 0x00 && bytes[1] == 0x00)
        {
            encoding = StrictUtf16Le;
            detectedEncoding = "utf-16le";
        }
        else
        {
            encoding = StrictUtf8;
            detectedEncoding = "utf-8";
        }

        ReadOnlySpan<byte> payload = bytes[bomLength..];
        if ((ReferenceEquals(encoding, StrictUtf16Le) || ReferenceEquals(encoding, StrictUtf16Be)) && (payload.Length % 2) != 0)
        {
            diagnostic = new YamlDiagnostic(
                "yaml_encoding_error",
                $"Invalid {detectedEncoding} input: odd byte count.",
                new SourceSpan(filePath, 1, 1, 1, 1));
            return false;
        }

        if ((ReferenceEquals(encoding, StrictUtf32Le) || ReferenceEquals(encoding, StrictUtf32Be)) && (payload.Length % 4) != 0)
        {
            diagnostic = new YamlDiagnostic(
                "yaml_encoding_error",
                $"Invalid {detectedEncoding} input: byte count is not a multiple of 4.",
                new SourceSpan(filePath, 1, 1, 1, 1));
            return false;
        }

        try
        {
            string decoded = encoding.GetString(payload);
            return TryValidateAndNormalizeText(decoded, filePath, maxBytes, checkByteLimit: false, out text, out diagnostic);
        }
        catch (DecoderFallbackException ex)
        {
            diagnostic = new YamlDiagnostic(
                "yaml_encoding_error",
                $"Invalid {detectedEncoding} byte sequence: {ex.Message}",
                new SourceSpan(filePath, 1, 1, 1, 1));
            return false;
        }
        catch (ArgumentException ex)
        {
            diagnostic = new YamlDiagnostic(
                "yaml_encoding_error",
                $"Invalid {detectedEncoding} byte sequence: {ex.Message}",
                new SourceSpan(filePath, 1, 1, 1, 1));
            return false;
        }
    }

    internal static bool TryDecodeString(
        string input,
        string? filePath,
        int maxBytes,
        out string text,
        out YamlDiagnostic? diagnostic)
    {
        return TryValidateAndNormalizeText(input, filePath, maxBytes, checkByteLimit: true, out text, out diagnostic);
    }

    private static bool TryValidateAndNormalizeText(
        string raw,
        string? filePath,
        int maxBytes,
        bool checkByteLimit,
        out string normalized,
        out YamlDiagnostic? diagnostic)
    {
        normalized = string.Empty;
        diagnostic = null;

        int start = raw.Length > 0 && raw[0] == '\uFEFF' ? 1 : 0;

        var builder = new StringBuilder(Math.Min(raw.Length - start, maxBytes));
        int line = 1;
        int col = 1;
        long utf8Bytes = 0;

        for (int i = start; i < raw.Length; i++)
        {
            char c = raw[i];
            if (c == '\r')
            {
                utf8Bytes += 1;
                if (i + 1 < raw.Length && raw[i + 1] == '\n')
                {
                    utf8Bytes += 1;
                    i++;
                }
                if (checkByteLimit && utf8Bytes > maxBytes)
                    return FailTooLarge(filePath, maxBytes, out diagnostic);
                builder.Append('\n');
                line++;
                col = 1;
                continue;
            }

            if (c == '\n')
            {
                utf8Bytes += 1;
                if (checkByteLimit && utf8Bytes > maxBytes)
                    return FailTooLarge(filePath, maxBytes, out diagnostic);
                builder.Append('\n');
                line++;
                col = 1;
                continue;
            }

            if (char.IsHighSurrogate(c))
            {
                if (i + 1 >= raw.Length || !char.IsLowSurrogate(raw[i + 1]))
                {
                    diagnostic = new YamlDiagnostic(
                        "yaml_encoding_error",
                        "Unpaired high UTF-16 surrogate character in YAML input.",
                        new SourceSpan(filePath, line, col, line, col));
                    return false;
                }

                utf8Bytes += 4;
                if (checkByteLimit && utf8Bytes > maxBytes)
                    return FailTooLarge(filePath, maxBytes, out diagnostic);
                builder.Append(c);
                builder.Append(raw[++i]);
                col += 2;
                continue;
            }

            if (char.IsLowSurrogate(c))
            {
                diagnostic = new YamlDiagnostic(
                    "yaml_encoding_error",
                    "Unpaired low UTF-16 surrogate character in YAML input.",
                    new SourceSpan(filePath, line, col, line, col));
                return false;
            }

            // YAML 1.2 §5.1 printable character set:
            // #x9 | #xA | #xD | [#x20-#x7E] | #x85 | [#xA0-#xD7FF] | [#xE000-#xFFFD]
            if (!IsAllowedYamlChar(c))
            {
                diagnostic = new YamlDiagnostic(
                    "yaml_encoding_error",
                    $"Disallowed control or non-character U+{(int)c:X4} in YAML input.",
                    new SourceSpan(filePath, line, col, line, col));
                return false;
            }

            utf8Bytes += c <= 0x7F ? 1 : (c <= 0x7FF ? 2 : 3);
            if (checkByteLimit && utf8Bytes > maxBytes)
                return FailTooLarge(filePath, maxBytes, out diagnostic);

            builder.Append(c);
            col++;
        }

        normalized = builder.ToString();
        return true;
    }

    private static bool FailTooLarge(string? filePath, int maxBytes, out YamlDiagnostic diagnostic)
    {
        diagnostic = new YamlDiagnostic(
            "yaml_input_too_large",
            $"YAML input exceeds the maximum allowed size of {maxBytes} bytes.",
            new SourceSpan(filePath, 1, 1, 1, 1));
        return false;
    }

    internal static bool IsAllowedYamlChar(char c) =>
        c == '\t' ||
        (c >= '\u0020' && c <= '\u007E') ||
        c == '\u0085' ||
        (c >= '\u00A0' && c <= '\uD7FF') ||
        (c >= '\uE000' && c <= '\uFFFD');
}
