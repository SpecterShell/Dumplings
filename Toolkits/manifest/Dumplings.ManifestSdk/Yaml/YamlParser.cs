// SPDX-License-Identifier: MIT
using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace Dumplings.ManifestSdk;

/// <summary>
/// Bounded, offline YAML 1.2 parser tailored for WinGet manifest lexical rules with exact 1-based source spans.
/// </summary>
public static class YamlParser
{
    private static readonly Regex SchemaHeaderRegex = new(
        @"^\s*#\s*yaml-language-server\s*:\s*\$schema\s*=\s*(?<Url>\S+)\s*$",
        RegexOptions.IgnoreCase | RegexOptions.Compiled | RegexOptions.CultureInvariant);

    private static readonly HashSet<string> SupportedTags = new(StringComparer.Ordinal)
    {
        "!",
        "!!str", "tag:yaml.org,2002:str",
        "!!null", "tag:yaml.org,2002:null",
        "!!bool", "tag:yaml.org,2002:bool",
        "!!int", "tag:yaml.org,2002:int",
        "!!float", "tag:yaml.org,2002:float",
        "!!seq", "tag:yaml.org,2002:seq",
        "!!map", "tag:yaml.org,2002:map",
    };

    public static YamlParseResult Parse(string text, string? filePath = null, YamlParserOptions? options = null)
    {
        ArgumentNullException.ThrowIfNull(text);
        options ??= YamlParserOptions.Default;
        ValidateOptions(options);

        if (!YamlTextDecoder.TryDecodeString(text, filePath, options.MaxBytes, out string normalized, out YamlDiagnostic? decodeDiag))
            return new YamlParseResult(null, [decodeDiag!], null, null, "string", 0, 0);

        return ParseNormalized(normalized, filePath, "string", options);
    }

    public static YamlParseResult Parse(ReadOnlySpan<byte> bytes, string? filePath = null, YamlParserOptions? options = null)
    {
        options ??= YamlParserOptions.Default;
        ValidateOptions(options);

        if (!YamlTextDecoder.TryDecodeBytes(bytes, filePath, options.MaxBytes, out string normalized, out string encoding, out YamlDiagnostic? decodeDiag))
            return new YamlParseResult(null, [decodeDiag!], null, null, encoding, 0, 0);

        return ParseNormalized(normalized, filePath, encoding, options);
    }

    public static YamlParseResult ParseFile(string path, YamlParserOptions? options = null)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(path);
        options ??= YamlParserOptions.Default;
        ValidateOptions(options);

        byte[] buffer;
        try
        {
            using FileStream stream = new(path, FileMode.Open, FileAccess.Read, FileShare.Read);
            if (stream.Length > options.MaxBytes)
            {
                return new YamlParseResult(
                    null,
                    [new YamlDiagnostic(
                        "yaml_input_too_large",
                        $"YAML input exceeds the maximum allowed size of {options.MaxBytes} bytes.",
                        new SourceSpan(path, 1, 1, 1, 1))],
                    null, null, null, 0, 0);
            }

            buffer = new byte[options.MaxBytes + 1];
            int total = 0;
            while (total < buffer.Length)
            {
                int read = stream.Read(buffer, total, buffer.Length - total);
                if (read == 0)
                    break;
                total += read;
            }

            if (total > options.MaxBytes)
            {
                return new YamlParseResult(
                    null,
                    [new YamlDiagnostic(
                        "yaml_input_too_large",
                        $"YAML input exceeds the maximum allowed size of {options.MaxBytes} bytes.",
                        new SourceSpan(path, 1, 1, 1, 1))],
                    null, null, null, 0, 0);
            }

            return Parse(buffer.AsSpan(0, total), path, options);
        }
        catch (IOException ex)
        {
            return new YamlParseResult(
                null,
                [new YamlDiagnostic("yaml_io_error", ex.Message, new SourceSpan(path, 1, 1, 1, 1))],
                null, null, null, 0, 0);
        }
        catch (UnauthorizedAccessException ex)
        {
            return new YamlParseResult(
                null,
                [new YamlDiagnostic("yaml_io_error", ex.Message, new SourceSpan(path, 1, 1, 1, 1))],
                null, null, null, 0, 0);
        }
    }

    private static void ValidateOptions(YamlParserOptions options)
    {
        if (options.MaxBytes < 1)
            throw new ArgumentOutOfRangeException(nameof(options), "MaxBytes must be at least 1.");
        if (options.MaxDepth < 1)
            throw new ArgumentOutOfRangeException(nameof(options), "MaxDepth must be at least 1.");
        if (options.MaxNodes < 1)
            throw new ArgumentOutOfRangeException(nameof(options), "MaxNodes must be at least 1.");
        if (options.MaxDiagnostics < 1)
            throw new ArgumentOutOfRangeException(nameof(options), "MaxDiagnostics must be at least 1.");
    }

    internal static string EscapeJsonPointer(string segment) =>
        segment.Replace("~", "~0", StringComparison.Ordinal).Replace("/", "~1", StringComparison.Ordinal);

    private static YamlParseResult ParseNormalized(string text, string? filePath, string encoding, YamlParserOptions options)
    {
        var state = new ParserState(text, filePath, options);
        YamlNode? root = state.ParseDocument();
        return new YamlParseResult(
            state.Diagnostics.Count == 0 ? root : null,
            state.Diagnostics.ToArray(),
            state.SchemaHeader,
            state.SchemaHeaderLine,
            encoding,
            state.NodeCount,
            state.MaxDepthReached);
    }

    private sealed class YamlAbortException : Exception;

    private readonly record struct Cursor(int Pos, int Line, int Col);

    private sealed class ParserState
    {
        private readonly string text;
        private readonly string? filePath;
        private readonly YamlParserOptions options;
        private int pos;
        private int line = 1;
        private int col = 1;
        private int depth;

        public List<YamlDiagnostic> Diagnostics { get; } = [];
        public string? SchemaHeader { get; private set; }
        public int? SchemaHeaderLine { get; private set; }
        public int NodeCount { get; private set; }
        public int MaxDepthReached { get; private set; }

        public ParserState(string text, string? filePath, YamlParserOptions options)
        {
            this.text = text;
            this.filePath = filePath;
            this.options = options;
        }

        private bool IsEof => pos >= text.Length;
        private char Peek(int offset = 0) => pos + offset < text.Length ? text[pos + offset] : '\0';
        private Cursor Save() => new(pos, line, col);

        private void Restore(Cursor c)
        {
            pos = c.Pos;
            line = c.Line;
            col = c.Col;
        }

        private char Advance()
        {
            char c = text[pos++];
            if (c == '\n')
            {
                line++;
                col = 1;
            }
            else
            {
                col++;
            }
            return c;
        }

        private SourceSpan SpanFrom(int startLine, int startCol)
        {
            int endLine = line;
            int endCol = col > 1 ? col - 1 : 1;
            if (endLine < startLine || (endLine == startLine && endCol < startCol))
            {
                endLine = startLine;
                endCol = startCol;
            }
            return new SourceSpan(filePath, startLine, startCol, endLine, endCol);
        }

        private SourceSpan PointSpan() => new(filePath, line, col, line, col);

        private void AddDiagnostic(
            string code,
            string message,
            SourceSpan span,
            string path = "",
            SourceSpan? relatedSpan = null,
            string? relatedPath = null,
            bool abort = false)
        {
            if (Diagnostics.Count < options.MaxDiagnostics)
                Diagnostics.Add(new YamlDiagnostic(code, message, span, path, relatedSpan, relatedPath));
            if (abort || Diagnostics.Count >= options.MaxDiagnostics)
                throw new YamlAbortException();
        }

        private void CountNode(SourceSpan span, string path)
        {
            NodeCount++;
            if (NodeCount > options.MaxNodes)
            {
                AddDiagnostic(
                    "yaml_node_limit",
                    $"YAML document exceeds the maximum allowed node count of {options.MaxNodes}.",
                    span,
                    path,
                    abort: true);
            }
        }

        private void EnterContainer(SourceSpan span, string path)
        {
            depth++;
            if (depth > MaxDepthReached)
                MaxDepthReached = depth;
            if (depth > options.MaxDepth)
            {
                AddDiagnostic(
                    "yaml_depth_limit",
                    $"YAML document exceeds the maximum allowed nesting depth of {options.MaxDepth}.",
                    span,
                    path,
                    abort: true);
            }
        }

        private void ExitContainer() => depth--;

        public YamlNode? ParseDocument()
        {
            try
            {
                bool sawDirective = false;
                bool sawDocStart = false;

                // Handle leading blank lines, comments, and directives.
                while (true)
                {
                    SkipBlankAndCommentLines();
                    if (IsEof)
                        break;

                    if (col == 1 && Peek() == '%')
                    {
                        if (sawDocStart)
                        {
                            AddDiagnostic("yaml_syntax_error", "Unexpected directive after document start marker.", PointSpan(), abort: true);
                        }
                        ParseDirective();
                        sawDirective = true;
                        continue;
                    }

                    if (col == 1 && IsDocumentStartMarker())
                    {
                        int sLine = line, sCol = col;
                        Advance(); Advance(); Advance();
                        SkipHorizontalWhitespace();
                        if (!IsEof && Peek() == '#')
                            SkipCommentToLineEnd();
                        sawDocStart = true;

                        // Content can appear on the same line as --- (e.g. "--- {a: 1}" or "--- hello").
                        if (!IsEof && Peek() == '\n')
                            Advance();
                        break;
                    }

                    if (sawDirective)
                    {
                        AddDiagnostic("yaml_syntax_error", "Expected '---' document start marker after directive.", PointSpan(), abort: true);
                    }

                    break;
                }

                // Skip blank/comment lines before root node unless content is on the '---' line.
                if (col == 1)
                    SkipBlankAndCommentLines();

                if (IsEof || (col == 1 && IsDocumentEndMarker()))
                {
                    if (!IsEof && col == 1 && IsDocumentEndMarker())
                    {
                        Advance(); Advance(); Advance();
                        ExpectLineEndOrComment();
                        CheckTrailingDocuments();
                    }

                    if (options.RequireMappingRoot)
                    {
                        AddDiagnostic("yaml_empty_document", "YAML manifest document is empty.", PointSpan());
                        return null;
                    }

                    SourceSpan emptySpan = PointSpan();
                    CountNode(emptySpan, "");
                    return new YamlScalarNode(string.Empty, YamlScalarStyle.Plain, emptySpan);
                }

                // Position at first non-space on line if at column 1.
                if (col == 1)
                {
                    ConsumeBlockIndentation();
                }

                int rootIndent = col - 1;
                YamlNode root = ParseBlockNode(rootIndent, parentIndent: -1, path: "");

                if (options.RequireMappingRoot && root.Kind != YamlNodeKind.Mapping)
                {
                    AddDiagnostic(
                        "yaml_non_mapping_root",
                        "The YAML manifest document root must be a mapping.",
                        root.Span,
                        "");
                }

                CheckTrailingDocuments();
                return root;
            }
            catch (YamlAbortException)
            {
                return null;
            }
        }

        private void ParseDirective()
        {
            int sLine = line, sCol = col;
            int startPos = pos;
            while (!IsEof && Peek() != '\n')
                Advance();

            string directiveLine = text[startPos..pos];
            int hashIdx = FindCommentIndex(directiveLine);
            if (hashIdx >= 0)
                directiveLine = directiveLine[..hashIdx];
            string trimmed = directiveLine.Trim();

            if (trimmed.StartsWith("%YAML", StringComparison.Ordinal))
            {
                string rest = trimmed[5..].Trim();
                if (rest is "1.2" or "1.1")
                {
                    if (!IsEof && Peek() == '\n')
                        Advance();
                    return;
                }

                AddDiagnostic(
                    "yaml_syntax_error",
                    $"Unsupported or malformed YAML directive '{trimmed}'.",
                    SpanFrom(sLine, sCol),
                    abort: true);
            }

            AddDiagnostic(
                "yaml_syntax_error",
                $"Unsupported YAML directive '{trimmed}'.",
                SpanFrom(sLine, sCol),
                abort: true);
        }

        private void CheckTrailingDocuments()
        {
            SkipBlankAndCommentLines();
            if (IsEof)
                return;

            if (col == 1 && IsDocumentEndMarker())
            {
                Advance(); Advance(); Advance();
                ExpectLineEndOrComment();
                SkipBlankAndCommentLines();
                if (IsEof)
                    return;

                if (col == 1 && IsDocumentStartMarker())
                {
                    int sLine = line, sCol = col;
                    Advance(); Advance(); Advance();
                    AddDiagnostic(
                        "yaml_multiple_documents",
                        "Multiple YAML documents in a single manifest file are not supported.",
                        SpanFrom(sLine, sCol),
                        abort: true);
                }

                AddDiagnostic(
                    "yaml_multiple_documents",
                    "Unexpected content after document end marker '...'.",
                    PointSpan(),
                    abort: true);
            }

            if (col == 1 && IsDocumentStartMarker())
            {
                int sLine = line, sCol = col;
                Advance(); Advance(); Advance();
                AddDiagnostic(
                    "yaml_multiple_documents",
                    "Multiple YAML documents in a single manifest file are not supported.",
                    SpanFrom(sLine, sCol),
                    abort: true);
            }

            ConsumeBlockIndentation();
            AddDiagnostic(
                "yaml_syntax_error",
                $"Unexpected trailing content '{Peek()}' at document level.",
                PointSpan(),
                abort: true);
        }

        private void SkipBlankAndCommentLines()
        {
            while (!IsEof)
            {
                Cursor lineStart = Save();
                while (!IsEof && (Peek() == ' ' || Peek() == '\t'))
                    Advance();

                if (IsEof)
                    return;

                if (Peek() == '\n')
                {
                    Advance();
                    continue;
                }

                if (Peek() == '#')
                {
                    SkipCommentToLineEnd(lineStart.Pos);
                    if (!IsEof && Peek() == '\n')
                        Advance();
                    continue;
                }

                Restore(lineStart);
                return;
            }
        }

        private void SkipCommentToLineEnd(int? fullLineStartPos = null)
        {
            int commentLine = line;
            int start = fullLineStartPos ?? pos;
            while (!IsEof && Peek() != '\n')
                Advance();

            if (SchemaHeader is null)
            {
                ReadOnlySpan<char> slice = text.AsSpan(start, pos - start);
                if (slice.IndexOf("yaml-language-server", StringComparison.OrdinalIgnoreCase) >= 0)
                {
                    Match match = SchemaHeaderRegex.Match(slice.ToString());
                    if (match.Success)
                    {
                        SchemaHeader = match.Groups["Url"].Value;
                        SchemaHeaderLine = commentLine;
                    }
                }
            }
        }

        private void SkipHorizontalWhitespace()
        {
            while (!IsEof && (Peek() == ' ' || Peek() == '\t'))
                Advance();
        }

        private int ConsumeBlockIndentation()
        {
            int spaces = 0;
            while (!IsEof)
            {
                char c = Peek();
                if (c == ' ')
                {
                    spaces++;
                    Advance();
                }
                else if (c == '\t')
                {
                    AddDiagnostic(
                        "yaml_syntax_error",
                        "Tab character is not allowed in YAML block indentation.",
                        PointSpan(),
                        abort: true);
                }
                else
                {
                    break;
                }
            }
            return spaces;
        }

        private int PeekLineIndent(out bool isEofOrDocMarker, out bool isSequenceItem)
        {
            Cursor saved = Save();
            SkipBlankAndCommentLines();
            if (IsEof || (col == 1 && (IsDocumentStartMarker() || IsDocumentEndMarker())))
            {
                isEofOrDocMarker = true;
                isSequenceItem = false;
                Restore(saved);
                return -1;
            }

            isEofOrDocMarker = false;
            int spaces = 0;
            while (!IsEof && Peek() == ' ')
            {
                spaces++;
                Advance();
            }

            // Tab check will happen when the caller actually consumes the line.
            isSequenceItem = IsBlockSequenceIndicator();
            Restore(saved);
            return spaces;
        }

        private bool IsDocumentStartMarker() =>
            pos + 2 < text.Length &&
            text[pos] == '-' && text[pos + 1] == '-' && text[pos + 2] == '-' &&
            IsMarkerDelimiter(pos + 3);

        private bool IsDocumentEndMarker() =>
            pos + 2 < text.Length &&
            text[pos] == '.' && text[pos + 1] == '.' && text[pos + 2] == '.' &&
            IsMarkerDelimiter(pos + 3);

        private bool IsMarkerDelimiter(int index) =>
            index >= text.Length || text[index] is ' ' or '\t' or '\n';

        private bool IsBlockSequenceIndicator() =>
            !IsEof && Peek() == '-' && (pos + 1 >= text.Length || text[pos + 1] is ' ' or '\t' or '\n');

        private bool IsExplicitKeyIndicator() =>
            !IsEof && Peek() == '?' && (pos + 1 >= text.Length || text[pos + 1] is ' ' or '\t' or '\n');

        private bool IsMappingValueIndicator(int index) =>
            index < text.Length && text[index] == ':' &&
            (index + 1 >= text.Length || text[index + 1] is ' ' or '\t' or '\n');

        private void ExpectLineEndOrComment()
        {
            SkipHorizontalWhitespace();
            if (IsEof)
                return;
            if (Peek() == '#')
                SkipCommentToLineEnd();
            if (IsEof)
                return;
            if (Peek() == '\n')
            {
                Advance();
                return;
            }

            AddDiagnostic(
                "yaml_syntax_error",
                $"Unexpected trailing token '{Peek()}' on line.",
                PointSpan(),
                abort: true);
        }

        private YamlNode ParseBlockNode(int blockIndent, int parentIndent, string path, bool allowBlockCollection = true)
        {
            string? tag = ParseNodeProperties(inFlow: false, path);
            if (tag is not null)
            {
                SkipHorizontalWhitespace();
                if (IsEof || Peek() == '\n' || Peek() == '#')
                {
                    if (!IsEof && Peek() == '#')
                        SkipCommentToLineEnd();
                    if (!IsEof && Peek() == '\n')
                        Advance();

                    int nextIndent = PeekLineIndent(out bool eofOrMarker, out bool nextIsSeq);
                    if (!eofOrMarker && (nextIndent > parentIndent || (nextIndent == parentIndent && nextIsSeq)))
                    {
                        SkipBlankAndCommentLines();
                        int consumed = ConsumeBlockIndentation();
                        return ParseBlockNodeWithTag(consumed, parentIndent, path, tag, allowBlockCollection: true);
                    }

                    SourceSpan nullSpan = PointSpan();
                    CountNode(nullSpan, path);
                    return new YamlScalarNode(string.Empty, YamlScalarStyle.Plain, nullSpan, tag);
                }
            }

            return ParseBlockNodeWithTag(blockIndent, parentIndent, path, tag, allowBlockCollection);
        }

        private YamlNode ParseBlockNodeWithTag(int blockIndent, int parentIndent, string path, string? tag, bool allowBlockCollection)
        {
            char c = Peek();

            if (IsBlockSequenceIndicator())
            {
                if (!allowBlockCollection)
                {
                    AddDiagnostic(
                        "yaml_syntax_error",
                        "Block sequence entry '-' cannot start on the same line as a mapping key.",
                        PointSpan(),
                        path,
                        abort: true);
                }
                return ParseBlockSequence(blockIndent, path, tag);
            }

            if (IsExplicitKeyIndicator())
            {
                int sLine = line, sCol = col;
                Advance();
                AddDiagnostic(
                    "yaml_complex_key_not_supported",
                    "Explicit or complex YAML mapping keys ('?') are not supported in WinGet manifests.",
                    SpanFrom(sLine, sCol),
                    path,
                    abort: true);
            }

            if (c == '[' || c == '{')
            {
                YamlNode flowNode = c == '['
                    ? ParseFlowSequence(path, tag)
                    : ParseFlowMapping(path, tag);

                SkipHorizontalWhitespace();
                if (IsMappingValueIndicator(pos))
                {
                    AddDiagnostic(
                        "yaml_complex_key_not_supported",
                        "Collection keys are not supported in WinGet manifests.",
                        flowNode.Span,
                        path,
                        abort: true);
                }

                ExpectLineEndOrComment();
                return flowNode;
            }

            if (c is '|' or '>')
                return ParseBlockScalar(parentIndent, path, tag);

            if (c is '"' or '\'')
            {
                Cursor beforeQuote = Save();
                int savedNodes = NodeCount;
                YamlScalarNode quoted = c == '"'
                    ? ParseDoubleQuotedScalar(path, tag)
                    : ParseSingleQuotedScalar(path, tag);

                Cursor afterQuote = Save();
                SkipHorizontalWhitespace();
                if (IsMappingValueIndicator(pos))
                {
                    if (!allowBlockCollection)
                    {
                        AddDiagnostic(
                            "yaml_syntax_error",
                            "Nested block mapping cannot start on the same line as a mapping key.",
                            PointSpan(),
                            path,
                            abort: true);
                    }

                    // Quoted key starts a block mapping at blockIndent.
                    Restore(beforeQuote);
                    NodeCount = savedNodes;
                    return ParseBlockMapping(blockIndent, path, tag: null, firstKeyTag: tag);
                }

                Restore(afterQuote);
                ExpectLineEndOrComment();
                return quoted;
            }

            if (c is '@' or '`' or '%' or ',' or ']' or '}')
            {
                AddDiagnostic(
                    "yaml_syntax_error",
                    $"Unexpected indicator character '{c}' starting a YAML node.",
                    PointSpan(),
                    path,
                    abort: true);
            }

            // Check if this starts a block mapping (plain key followed by ': ' or ':\n' or ':EOF').
            if (HasPlainBlockMappingColonOnCurrentLine())
            {
                if (!allowBlockCollection)
                {
                    AddDiagnostic(
                        "yaml_syntax_error",
                        "Nested block mapping cannot start on the same line as a mapping key.",
                        PointSpan(),
                        path,
                        abort: true);
                }

                return ParseBlockMapping(blockIndent, path, tag: null, firstKeyTag: tag);
            }

            return ParseBlockPlainScalar(parentIndent, path, tag);
        }

        private string? ParseNodeProperties(bool inFlow, string path)
        {
            string? tag = null;
            while (!IsEof)
            {
                char c = Peek();
                if (c == '&')
                {
                    int sLine = line, sCol = col;
                    Advance();
                    int nameStart = pos;
                    while (!IsEof && !IsAnchorTerminator(Peek(), inFlow))
                        Advance();

                    string anchorName = text[nameStart..pos];
                    if (anchorName.Length == 0)
                    {
                        AddDiagnostic("yaml_syntax_error", "Empty YAML anchor name after '&'.", SpanFrom(sLine, sCol), path, abort: true);
                    }

                    AddDiagnostic(
                        "yaml_anchor_not_supported",
                        $"YAML anchor '&{anchorName}' is not supported in WinGet manifests.",
                        SpanFrom(sLine, sCol),
                        path,
                        abort: true);
                }
                else if (c == '*')
                {
                    int sLine = line, sCol = col;
                    Advance();
                    int nameStart = pos;
                    while (!IsEof && !IsAnchorTerminator(Peek(), inFlow))
                        Advance();

                    string aliasName = text[nameStart..pos];
                    if (aliasName.Length == 0)
                    {
                        AddDiagnostic("yaml_syntax_error", "Empty YAML alias name after '*'.", SpanFrom(sLine, sCol), path, abort: true);
                    }

                    AddDiagnostic(
                        "yaml_alias_not_supported",
                        $"YAML alias '*{aliasName}' is not supported in WinGet manifests.",
                        SpanFrom(sLine, sCol),
                        path,
                        abort: true);
                }
                else if (c == '!')
                {
                    if (tag is not null)
                    {
                        AddDiagnostic("yaml_syntax_error", "Multiple YAML tags on a single node are not allowed.", PointSpan(), path, abort: true);
                    }
                    tag = ParseTag(inFlow, path);
                    SkipHorizontalWhitespace();
                    continue;
                }

                break;
            }

            return tag;
        }

        private string ParseTag(bool inFlow, string path)
        {
            int sLine = line, sCol = col;
            int startPos = pos;
            Advance(); // consume '!'

            if (!IsEof && Peek() == '<')
            {
                Advance(); // consume '<'
                int uriStart = pos;
                while (!IsEof && Peek() != '>' && Peek() != '\n' && Peek() != ' ' && Peek() != '\t')
                    Advance();
                if (IsEof || Peek() != '>')
                {
                    AddDiagnostic("yaml_syntax_error", "Unterminated verbatim YAML tag '!<...>'.", SpanFrom(sLine, sCol), path, abort: true);
                }
                string verbatim = text[uriStart..pos];
                Advance(); // consume '>'
                if (!SupportedTags.Contains(verbatim))
                {
                    AddDiagnostic("yaml_invalid_tag", $"Unsupported YAML tag '!<{verbatim}>'.", SpanFrom(sLine, sCol), path, abort: true);
                }
                return verbatim;
            }

            while (!IsEof && !IsAnchorTerminator(Peek(), inFlow))
                Advance();

            string rawTag = text[startPos..pos];
            if (!SupportedTags.Contains(rawTag))
            {
                AddDiagnostic("yaml_invalid_tag", $"Unsupported YAML tag '{rawTag}'.", SpanFrom(sLine, sCol), path, abort: true);
            }

            return rawTag;
        }

        private static bool IsAnchorTerminator(char c, bool inFlow) =>
            c is ' ' or '\t' or '\n' || (inFlow && c is ',' or '[' or ']' or '{' or '}');

        private bool HasPlainBlockMappingColonOnCurrentLine()
        {
            int i = pos;
            while (i < text.Length && text[i] != '\n')
            {
                char c = text[i];
                if (c == '#' && i > pos && text[i - 1] is ' ' or '\t')
                    return false;
                if (c == ':' && (i + 1 >= text.Length || text[i + 1] is ' ' or '\t' or '\n'))
                    return true;
                i++;
            }
            return false;
        }

        private YamlMappingNode ParseBlockMapping(int mapIndent, string path, string? tag = null, string? firstKeyTag = null)
        {
            int mapStartLine = line, mapStartCol = col;
            SourceSpan startSpan = PointSpan();
            EnterContainer(startSpan, path);
            CountNode(startSpan, path);

            List<YamlMappingEntry> entries = [];
            Dictionary<string, YamlScalarNode> seenKeys = new(StringComparer.Ordinal);
            bool firstEntry = true;

            try
            {
                while (true)
                {
                    if (!firstEntry)
                    {
                        SkipBlankAndCommentLines();
                        if (IsEof || (col == 1 && (IsDocumentStartMarker() || IsDocumentEndMarker())))
                            break;

                        int nextIndent = PeekLineIndent(out bool eofOrMarker, out _);
                        if (eofOrMarker || nextIndent < mapIndent)
                            break;

                        int consumed = ConsumeBlockIndentation();
                        if (consumed > mapIndent)
                        {
                            AddDiagnostic(
                                "yaml_syntax_error",
                                $"Unexpected indentation: expected column {mapIndent + 1} for mapping key, found column {consumed + 1}.",
                                PointSpan(),
                                path,
                                abort: true);
                        }

                        if (IsBlockSequenceIndicator())
                            break;
                    }

                    string? keyTag = firstEntry ? firstKeyTag : null;
                    firstEntry = false;

                    if (keyTag is null)
                    {
                        keyTag = ParseNodeProperties(inFlow: false, path);
                        if (keyTag is not null)
                            SkipHorizontalWhitespace();
                    }

                    if (IsExplicitKeyIndicator())
                    {
                        int qLine = line, qCol = col;
                        Advance();
                        AddDiagnostic(
                            "yaml_complex_key_not_supported",
                            "Explicit or complex YAML mapping keys ('?') are not supported in WinGet manifests.",
                            SpanFrom(qLine, qCol),
                            path,
                            abort: true);
                    }

                    YamlScalarNode keyNode = ParseBlockMappingKey(path, keyTag);
                    string entryPath = path + "/" + EscapeJsonPointer(keyNode.Value);

                    if (!options.AllowDuplicateKeys && seenKeys.TryGetValue(keyNode.Value, out YamlScalarNode? previousKey))
                    {
                        AddDiagnostic(
                            "yaml_duplicate_key",
                            $"Duplicate mapping key '{keyNode.Value}'.",
                            keyNode.Span,
                            entryPath,
                            previousKey.Span,
                            entryPath);
                    }
                    else
                    {
                        seenKeys.TryAdd(keyNode.Value, keyNode);
                    }

                    // Consume ':'
                    if (IsEof || Peek() != ':')
                    {
                        AddDiagnostic(
                            "yaml_syntax_error",
                            "Expected ':' after YAML mapping key.",
                            PointSpan(),
                            entryPath,
                            abort: true);
                    }
                    Advance(); // ':'
                    SourceSpan afterColonSpan = PointSpan();

                    // Parse value (same line or next indented line).
                    SkipHorizontalWhitespace();
                    YamlNode valueNode;
                    if (IsEof || Peek() == '\n' || Peek() == '#')
                    {
                        if (!IsEof && Peek() == '#')
                            SkipCommentToLineEnd();
                        if (!IsEof && Peek() == '\n')
                            Advance();

                        int nextIndent = PeekLineIndent(out bool eofOrMarker, out bool nextIsSeq);
                        if (!eofOrMarker && (nextIndent > mapIndent || (nextIndent == mapIndent && nextIsSeq)))
                        {
                            SkipBlankAndCommentLines();
                            int valueIndent = ConsumeBlockIndentation();
                            valueNode = ParseBlockNode(valueIndent, parentIndent: mapIndent, path: entryPath);
                        }
                        else
                        {
                            CountNode(afterColonSpan, entryPath);
                            valueNode = new YamlScalarNode(string.Empty, YamlScalarStyle.Plain, afterColonSpan);
                        }
                    }
                    else
                    {
                        int inlineIndent = col - 1;
                        valueNode = ParseBlockNode(inlineIndent, parentIndent: mapIndent, path: entryPath, allowBlockCollection: false);
                    }

                    SourceSpan entrySpan = new(
                        filePath,
                        keyNode.Span.StartLine,
                        keyNode.Span.StartColumn,
                        valueNode.Span.EndLine,
                        valueNode.Span.EndColumn);
                    entries.Add(new YamlMappingEntry(keyNode, valueNode, entrySpan));
                }
            }
            finally
            {
                ExitContainer();
            }

            SourceSpan mapSpan = entries.Count > 0
                ? new SourceSpan(filePath, mapStartLine, mapStartCol, entries[^1].Span.EndLine, entries[^1].Span.EndColumn)
                : SpanFrom(mapStartLine, mapStartCol);
            return new YamlMappingNode(entries, mapSpan, tag);
        }

        private YamlScalarNode ParseBlockMappingKey(string parentPath, string? keyTag)
        {
            char c = Peek();
            if (c == '"')
            {
                YamlScalarNode q = ParseDoubleQuotedScalar(parentPath, keyTag);
                SkipHorizontalWhitespace();
                return q;
            }

            if (c == '\'')
            {
                YamlScalarNode q = ParseSingleQuotedScalar(parentPath, keyTag);
                SkipHorizontalWhitespace();
                return q;
            }

            if (c is '[' or '{')
            {
                AddDiagnostic(
                    "yaml_complex_key_not_supported",
                    "Collection keys are not supported in WinGet manifests.",
                    PointSpan(),
                    parentPath,
                    abort: true);
            }

            if (c is '@' or '`' or '%' or ',' or ']' or '}')
            {
                AddDiagnostic(
                    "yaml_syntax_error",
                    $"Invalid character '{c}' starting a YAML mapping key.",
                    PointSpan(),
                    parentPath,
                    abort: true);
            }

            int startLine = line, startCol = col;
            int startPos = pos;
            int endPos = pos;
            int endLine = line, endCol = col;

            while (!IsEof && Peek() != '\n')
            {
                if (IsMappingValueIndicator(pos))
                    break;
                if (Peek() == '#' && pos > startPos && text[pos - 1] is ' ' or '\t')
                {
                    AddDiagnostic(
                        "yaml_syntax_error",
                        "Expected ':' after mapping key before comment.",
                        PointSpan(),
                        parentPath,
                        abort: true);
                }

                char ch = Advance();
                if (ch is not (' ' or '\t'))
                {
                    endPos = pos;
                    endLine = line;
                    endCol = col - 1;
                }
            }

            if (IsEof || Peek() != ':')
            {
                AddDiagnostic(
                    "yaml_syntax_error",
                    "Expected ':' after mapping key.",
                    SpanFrom(startLine, startCol),
                    parentPath,
                    abort: true);
            }

            string rawKey = text[startPos..endPos];
            if (rawKey.Length == 0)
            {
                AddDiagnostic(
                    "yaml_syntax_error",
                    "Empty mapping key before ':'.",
                    SpanFrom(startLine, startCol),
                    parentPath,
                    abort: true);
            }

            SourceSpan keySpan = new(filePath, startLine, startCol, endLine, endCol);
            CountNode(keySpan, parentPath);
            return new YamlScalarNode(rawKey, YamlScalarStyle.Plain, keySpan, keyTag);
        }

        private YamlSequenceNode ParseBlockSequence(int seqIndent, string path, string? tag)
        {
            int seqStartLine = line, seqStartCol = col;
            SourceSpan startSpan = PointSpan();
            EnterContainer(startSpan, path);
            CountNode(startSpan, path);

            List<YamlNode> items = [];
            bool firstItem = true;

            try
            {
                while (true)
                {
                    if (!firstItem)
                    {
                        SkipBlankAndCommentLines();
                        if (IsEof || (col == 1 && (IsDocumentStartMarker() || IsDocumentEndMarker())))
                            break;

                        int nextIndent = PeekLineIndent(out bool eofOrMarker, out bool nextIsSeq);
                        if (eofOrMarker || nextIndent < seqIndent)
                            break;
                        if (nextIndent == seqIndent && !nextIsSeq)
                            break;

                        int consumed = ConsumeBlockIndentation();
                        if (consumed > seqIndent)
                        {
                            AddDiagnostic(
                                "yaml_syntax_error",
                                $"Unexpected indentation in block sequence: expected column {seqIndent + 1}, found column {consumed + 1}.",
                                PointSpan(),
                                path,
                                abort: true);
                        }

                        if (!IsBlockSequenceIndicator())
                            break;
                    }

                    firstItem = false;
                    string itemPath = FormattableString.Invariant($"{path}/{items.Count}");

                    Advance(); // consume '-'
                    SourceSpan afterDashSpan = PointSpan();
                    SkipHorizontalWhitespace();

                    YamlNode itemNode;
                    if (IsEof || Peek() == '\n' || Peek() == '#')
                    {
                        if (!IsEof && Peek() == '#')
                            SkipCommentToLineEnd();
                        if (!IsEof && Peek() == '\n')
                            Advance();

                        int nextIndent = PeekLineIndent(out bool eofOrMarker, out _);
                        if (!eofOrMarker && nextIndent > seqIndent)
                        {
                            SkipBlankAndCommentLines();
                            int childIndent = ConsumeBlockIndentation();
                            itemNode = ParseBlockNode(childIndent, parentIndent: seqIndent, path: itemPath);
                        }
                        else
                        {
                            CountNode(afterDashSpan, itemPath);
                            itemNode = new YamlScalarNode(string.Empty, YamlScalarStyle.Plain, afterDashSpan);
                        }
                    }
                    else
                    {
                        int itemIndent = col - 1;
                        itemNode = ParseBlockNode(itemIndent, parentIndent: seqIndent, path: itemPath);
                    }

                    items.Add(itemNode);
                }
            }
            finally
            {
                ExitContainer();
            }

            SourceSpan seqSpan = items.Count > 0
                ? new SourceSpan(filePath, seqStartLine, seqStartCol, items[^1].Span.EndLine, items[^1].Span.EndColumn)
                : SpanFrom(seqStartLine, seqStartCol);
            return new YamlSequenceNode(items, seqSpan, tag);
        }

        private YamlScalarNode ParseBlockPlainScalar(int parentIndent, string path, string? tag)
        {
            int startLine = line, startCol = col;
            StringBuilder sb = new();
            int endLine = startLine, endCol = startCol;

            ReadPlainSegment(sb, inFlow: false, ref endLine, ref endCol);
            if (!IsEof && Peek() == '#')
                SkipCommentToLineEnd();
            if (!IsEof && Peek() == '\n')
                Advance();

            // Multi-line folded plain scalar continuation lines (strictly more indented than parentIndent).
            while (!IsEof)
            {
                Cursor checkpoint = Save();
                int blankLines = 0;

                while (!IsEof)
                {
                    Cursor lineCursor = Save();
                    while (!IsEof && (Peek() == ' ' || Peek() == '\t'))
                        Advance();

                    if (IsEof)
                    {
                        Restore(checkpoint);
                        goto Done;
                    }

                    if (Peek() == '\n')
                    {
                        blankLines++;
                        Advance();
                        continue;
                    }

                    if (Peek() == '#')
                    {
                        // Comment ends multi-line plain scalar.
                        Restore(checkpoint);
                        goto Done;
                    }

                    Restore(lineCursor);
                    break;
                }

                if (IsEof || (col == 1 && (IsDocumentStartMarker() || IsDocumentEndMarker())))
                {
                    Restore(checkpoint);
                    break;
                }

                // Count leading spaces without failing on tabs yet; if indent <= parentIndent, stop.
                int leadSpaces = 0;
                while (!IsEof && Peek() == ' ')
                {
                    leadSpaces++;
                    Advance();
                }

                if (leadSpaces <= parentIndent)
                {
                    Restore(checkpoint);
                    break;
                }

                // If a tab follows spaces before continuation content at indent > parentIndent, that's a tab-indent error.
                if (Peek() == '\t')
                {
                    AddDiagnostic(
                        "yaml_syntax_error",
                        "Tab character is not allowed in YAML block indentation.",
                        PointSpan(),
                        path,
                        abort: true);
                }

                // A continuation line cannot start a block sequence or contain a mapping colon.
                if (IsBlockSequenceIndicator() || IsExplicitKeyIndicator() || HasPlainBlockMappingColonOnCurrentLine())
                {
                    Restore(checkpoint);
                    break;
                }

                if (blankLines == 0)
                    sb.Append(' ');
                else
                    sb.Append('\n', blankLines);

                ReadPlainSegment(sb, inFlow: false, ref endLine, ref endCol);
                if (!IsEof && Peek() == '#')
                    SkipCommentToLineEnd();
                if (!IsEof && Peek() == '\n')
                    Advance();
            }

        Done:
            SourceSpan span = new(filePath, startLine, startCol, endLine, endCol);
            CountNode(span, path);
            return new YamlScalarNode(sb.ToString(), YamlScalarStyle.Plain, span, tag);
        }

        private void ReadPlainSegment(StringBuilder sb, bool inFlow, ref int endLine, ref int endCol)
        {
            int segStart = pos;
            int trimmedEnd = pos;
            int segEndLine = line, segEndCol = col;

            while (!IsEof && Peek() != '\n')
            {
                char c = Peek();
                if (c == '#' && pos > segStart && text[pos - 1] is ' ' or '\t')
                    break;

                if (inFlow)
                {
                    if (c is ',' or '[' or ']' or '{' or '}')
                        break;
                    if (c == ':' && (pos + 1 >= text.Length || text[pos + 1] is ' ' or '\t' or '\n' or ',' or '[' or ']' or '{' or '}'))
                        break;
                }
                else
                {
                    if (IsMappingValueIndicator(pos))
                    {
                        AddDiagnostic(
                            "yaml_syntax_error",
                            "Mapping value indicator ':' is not allowed inside a plain scalar.",
                            PointSpan(),
                            abort: true);
                    }
                }

                Advance();
                if (c is not (' ' or '\t'))
                {
                    trimmedEnd = pos;
                    segEndLine = line;
                    segEndCol = col - 1;
                }
            }

            if (trimmedEnd > segStart)
            {
                sb.Append(text, segStart, trimmedEnd - segStart);
                endLine = segEndLine;
                endCol = segEndCol;
            }
        }

        private YamlScalarNode ParseDoubleQuotedScalar(string path, string? tag)
        {
            int startLine = line, startCol = col;
            Advance(); // consume opening '"'
            StringBuilder sb = new();
            int protectedLength = 0;

            while (!IsEof)
            {
                char c = Peek();
                if (c == '"')
                {
                    int endLine = line, endCol = col;
                    Advance(); // consume closing '"'
                    SourceSpan span = new(filePath, startLine, startCol, endLine, endCol);
                    CountNode(span, path);
                    return new YamlScalarNode(sb.ToString(), YamlScalarStyle.DoubleQuoted, span, tag);
                }

                if (c == '\\')
                {
                    ParseDoubleQuoteEscape(sb, path);
                    protectedLength = sb.Length;
                    continue;
                }

                if (c == '\n')
                {
                    FoldQuotedNewline(sb, protectedLength);
                    protectedLength = sb.Length;
                    continue;
                }

                sb.Append(Advance());
            }

            AddDiagnostic(
                "yaml_syntax_error",
                "Unterminated double-quoted string.",
                new SourceSpan(filePath, startLine, startCol, line, col),
                path,
                abort: true);
            throw new YamlAbortException();
        }

        private void ParseDoubleQuoteEscape(StringBuilder sb, string path)
        {
            int escLine = line, escCol = col;
            Advance(); // consume '\'
            if (IsEof)
            {
                AddDiagnostic("yaml_syntax_error", "Unterminated escape sequence in double-quoted string.", SpanFrom(escLine, escCol), path, abort: true);
            }

            char esc = Advance();
            switch (esc)
            {
                case '0': sb.Append('\0'); break;
                case 'a': sb.Append('\a'); break;
                case 'b': sb.Append('\b'); break;
                case 't':
                case '\t': sb.Append('\t'); break;
                case 'n': sb.Append('\n'); break;
                case 'v': sb.Append('\v'); break;
                case 'f': sb.Append('\f'); break;
                case 'r': sb.Append('\r'); break;
                case 'e': sb.Append('\x1B'); break;
                case ' ': sb.Append(' '); break;
                case '"': sb.Append('"'); break;
                case '/': sb.Append('/'); break;
                case '\\': sb.Append('\\'); break;
                case 'N': sb.Append('\u0085'); break;
                case '_': sb.Append('\u00A0'); break;
                case 'L': sb.Append('\u2028'); break;
                case 'P': sb.Append('\u2029'); break;
                case '\n':
                    // Escaped line break: discard newline and leading horizontal whitespace on next line.
                    SkipHorizontalWhitespace();
                    break;
                case 'x':
                    sb.Append((char)ReadHexEscape(2, escLine, escCol, path));
                    break;
                case 'u':
                    int codeUnit = ReadHexEscape(4, escLine, escCol, path);
                    if (codeUnit is >= 0xD800 and <= 0xDBFF)
                    {
                        // Expect immediately following low surrogate \uXXXX.
                        if (pos + 5 < text.Length && text[pos] == '\\' && text[pos + 1] == 'u')
                        {
                            Advance(); // '\'
                            Advance(); // 'u'
                            int low = ReadHexEscape(4, escLine, escCol, path);
                            if (low is >= 0xDC00 and <= 0xDFFF)
                            {
                                sb.Append((char)codeUnit);
                                sb.Append((char)low);
                                break;
                            }
                        }
                        AddDiagnostic("yaml_encoding_error", "Unpaired high surrogate escape in double-quoted string.", SpanFrom(escLine, escCol), path, abort: true);
                    }
                    else if (codeUnit is >= 0xDC00 and <= 0xDFFF)
                    {
                        AddDiagnostic("yaml_encoding_error", "Unpaired low surrogate escape in double-quoted string.", SpanFrom(escLine, escCol), path, abort: true);
                    }
                    sb.Append((char)codeUnit);
                    break;
                case 'U':
                    int codePoint = ReadHexEscape(8, escLine, escCol, path);
                    if (codePoint is < 0 or > 0x10FFFF or (>= 0xD800 and <= 0xDFFF))
                    {
                        AddDiagnostic("yaml_encoding_error", $"Invalid Unicode scalar value U+{codePoint:X} in \\U escape.", SpanFrom(escLine, escCol), path, abort: true);
                    }
                    sb.Append(char.ConvertFromUtf32(codePoint));
                    break;
                default:
                    AddDiagnostic(
                        "yaml_syntax_error",
                        $"Unknown escape sequence '\\{esc}' in double-quoted string.",
                        SpanFrom(escLine, escCol),
                        path,
                        abort: true);
                    break;
            }
        }

        private int ReadHexEscape(int digits, int escLine, int escCol, string path)
        {
            if (pos + digits > text.Length)
            {
                AddDiagnostic("yaml_syntax_error", $"Truncated hex escape sequence (expected {digits} hex digits).", SpanFrom(escLine, escCol), path, abort: true);
            }

            int start = pos;
            for (int i = 0; i < digits; i++)
            {
                char h = Peek();
                if (!Uri.IsHexDigit(h))
                {
                    AddDiagnostic("yaml_syntax_error", $"Invalid hex digit '{h}' in escape sequence.", SpanFrom(escLine, escCol), path, abort: true);
                }
                Advance();
            }

            return int.Parse(text.AsSpan(start, digits), NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture);
        }

        private YamlScalarNode ParseSingleQuotedScalar(string path, string? tag)
        {
            int startLine = line, startCol = col;
            Advance(); // consume opening '\''
            StringBuilder sb = new();

            while (!IsEof)
            {
                char c = Peek();
                if (c == '\'')
                {
                    if (Peek(1) == '\'')
                    {
                        Advance();
                        Advance();
                        sb.Append('\'');
                        continue;
                    }

                    int endLine = line, endCol = col;
                    Advance(); // consume closing '\''
                    SourceSpan span = new(filePath, startLine, startCol, endLine, endCol);
                    CountNode(span, path);
                    return new YamlScalarNode(sb.ToString(), YamlScalarStyle.SingleQuoted, span, tag);
                }

                if (c == '\n')
                {
                    FoldQuotedNewline(sb);
                    continue;
                }

                sb.Append(Advance());
            }

            AddDiagnostic(
                "yaml_syntax_error",
                "Unterminated single-quoted string.",
                new SourceSpan(filePath, startLine, startCol, line, col),
                path,
                abort: true);
            throw new YamlAbortException();
        }

        private void FoldQuotedNewline(StringBuilder sb, int protectedLength = 0)
        {
            // Trim trailing unescaped spaces/tabs before the newline.
            while (sb.Length > protectedLength && sb[^1] is ' ' or '\t')
                sb.Length--;

            int newlineCount = 0;
            while (!IsEof && Peek() == '\n')
            {
                Advance();
                newlineCount++;
                SkipHorizontalWhitespace();
            }

            if (newlineCount == 1)
                sb.Append(' ');
            else if (newlineCount > 1)
                sb.Append('\n', newlineCount - 1);
        }

        private YamlScalarNode ParseBlockScalar(int parentIndent, string path, string? tag)
        {
            int startLine = line, startCol = col;
            char indicator = Advance(); // '|' or '>'
            YamlScalarStyle style = indicator == '|' ? YamlScalarStyle.Literal : YamlScalarStyle.Folded;

            char chomp = 'c'; // 'c' = clip, '-' = strip, '+' = keep
            int explicitIndent = 0;
            bool sawChomp = false;
            bool sawIndent = false;

            while (!IsEof && Peek() != '\n' && Peek() != ' ' && Peek() != '\t' && Peek() != '#')
            {
                char h = Peek();
                if (h is '-' or '+' && !sawChomp)
                {
                    chomp = h;
                    sawChomp = true;
                    Advance();
                }
                else if (h is >= '1' and <= '9' && !sawIndent)
                {
                    explicitIndent = h - '0';
                    sawIndent = true;
                    Advance();
                }
                else
                {
                    AddDiagnostic(
                        "yaml_syntax_error",
                        $"Invalid block scalar header character '{h}'.",
                        PointSpan(),
                        path,
                        abort: true);
                }
            }

            SkipHorizontalWhitespace();
            if (!IsEof && Peek() == '#')
                SkipCommentToLineEnd();
            if (!IsEof && Peek() != '\n')
            {
                AddDiagnostic("yaml_syntax_error", "Unexpected content in block scalar header.", PointSpan(), path, abort: true);
            }
            if (!IsEof && Peek() == '\n')
                Advance();

            int baseIndent = Math.Max(0, parentIndent);
            int contentIndent = explicitIndent > 0 ? baseIndent + explicitIndent : -1;

            List<(string Content, bool IsEmpty, int ExtraIndent)> rawLines = [];
            int maxLeadingEmptySpaces = 0;
            int endLine = startLine, endCol = startCol;

            while (!IsEof)
            {
                Cursor lineStart = Save();
                if (col == 1 && (IsDocumentStartMarker() || IsDocumentEndMarker()))
                    break;

                int spaces = 0;
                while (!IsEof && Peek() == ' ')
                {
                    spaces++;
                    Advance();
                }

                if (IsEof || Peek() == '\n')
                {
                    if (contentIndent < 0)
                    {
                        if (spaces > maxLeadingEmptySpaces)
                            maxLeadingEmptySpaces = spaces;
                        rawLines.Add((string.Empty, true, spaces));
                    }
                    else
                    {
                        string extra = spaces > contentIndent ? new string(' ', spaces - contentIndent) : string.Empty;
                        rawLines.Add((extra, extra.Length == 0, Math.Max(0, spaces - contentIndent)));
                    }

                    endLine = line;
                    endCol = col;
                    if (!IsEof && Peek() == '\n')
                        Advance();
                    continue;
                }

                if (contentIndent < 0)
                {
                    if (spaces <= parentIndent)
                    {
                        Restore(lineStart);
                        break;
                    }

                    if (maxLeadingEmptySpaces > spaces)
                    {
                        AddDiagnostic(
                            "yaml_syntax_error",
                            "Leading empty line in block scalar has more spaces than the first content line.",
                            PointSpan(),
                            path,
                            abort: true);
                    }

                    contentIndent = spaces;
                    // Adjust any leading empty lines collected prior to indent detection.
                    for (int i = 0; i < rawLines.Count; i++)
                        rawLines[i] = (string.Empty, true, 0);
                }
                else if (spaces < contentIndent)
                {
                    Restore(lineStart);
                    break;
                }

                // Read content from contentIndent to end of line.
                int contentStartPos = lineStart.Pos + contentIndent;
                while (!IsEof && Peek() != '\n')
                    Advance();

                string lineText = text[contentStartPos..pos];
                endLine = line;
                endCol = col > 1 ? col - 1 : 1;
                rawLines.Add((lineText, false, spaces - contentIndent));

                if (!IsEof && Peek() == '\n')
                    Advance();
            }

            // Separate trailing empty lines for chomping.
            int lastContentIndex = rawLines.Count - 1;
            while (lastContentIndex >= 0 && rawLines[lastContentIndex].IsEmpty)
                lastContentIndex--;

            StringBuilder sb = new();
            if (lastContentIndex >= 0)
            {
                if (style == YamlScalarStyle.Literal)
                {
                    for (int i = 0; i <= lastContentIndex; i++)
                    {
                        if (i > 0)
                            sb.Append('\n');
                        sb.Append(rawLines[i].Content);
                    }
                }
                else
                {
                    // Folded scalar (YAML 1.2 §8.1.3).
                    for (int i = 0; i <= lastContentIndex; i++)
                    {
                        var current = rawLines[i];
                        if (i == 0)
                        {
                            sb.Append(current.Content);
                            continue;
                        }

                        var prev = rawLines[i - 1];
                        bool prevMoreIndented = !prev.IsEmpty && (prev.ExtraIndent > 0 || (prev.Content.Length > 0 && prev.Content[0] == '\t'));
                        bool currMoreIndented = !current.IsEmpty && (current.ExtraIndent > 0 || (current.Content.Length > 0 && current.Content[0] == '\t'));

                        if (current.IsEmpty)
                        {
                            sb.Append('\n');
                        }
                        else if (prev.IsEmpty)
                        {
                            if (i >= 2 && !rawLines[i - 2].IsEmpty && !currMoreIndented)
                            {
                                // One empty line between normal lines already wrote one '\n', which is the paragraph break.
                                // If the line before the empty line was more-indented, preserve the break.
                                if (rawLines[i - 2].ExtraIndent > 0 || (rawLines[i - 2].Content.Length > 0 && rawLines[i - 2].Content[0] == '\t'))
                                    sb.Append('\n');
                            }
                            else if (currMoreIndented)
                            {
                                sb.Append('\n');
                            }
                            sb.Append(current.Content);
                        }
                        else if (prevMoreIndented || currMoreIndented)
                        {
                            sb.Append('\n');
                            sb.Append(current.Content);
                        }
                        else
                        {
                            sb.Append(' ');
                            sb.Append(current.Content);
                        }
                    }
                }

                if (chomp == 'c')
                {
                    sb.Append('\n');
                }
                else if (chomp == '+')
                {
                    sb.Append('\n');
                    int trailingEmpty = rawLines.Count - 1 - lastContentIndex;
                    if (trailingEmpty > 0)
                        sb.Append('\n', trailingEmpty);
                }
            }
            else if (chomp == '+')
            {
                if (rawLines.Count > 0)
                    sb.Append('\n', rawLines.Count);
            }

            SourceSpan span = new(filePath, startLine, startCol, endLine, endCol);
            CountNode(span, path);
            return new YamlScalarNode(sb.ToString(), style, span, tag);
        }

        private YamlSequenceNode ParseFlowSequence(string path, string? tag)
        {
            int startLine = line, startCol = col;
            SourceSpan startSpan = PointSpan();
            EnterContainer(startSpan, path);
            CountNode(startSpan, path);
            Advance(); // consume '['

            List<YamlNode> items = [];
            try
            {
                while (true)
                {
                    SkipFlowWhitespaceAndComments();
                    if (IsEof)
                    {
                        AddDiagnostic("yaml_syntax_error", "Unterminated flow sequence '['.", startSpan, path, abort: true);
                    }

                    if (Peek() == ']')
                    {
                        int endLine = line, endCol = col;
                        Advance();
                        return new YamlSequenceNode(items, new SourceSpan(filePath, startLine, startCol, endLine, endCol), tag);
                    }

                    string itemPath = FormattableString.Invariant($"{path}/{items.Count}");
                    items.Add(ParseFlowNode(itemPath));

                    SkipFlowWhitespaceAndComments();
                    if (IsEof)
                    {
                        AddDiagnostic("yaml_syntax_error", "Unterminated flow sequence '['.", startSpan, path, abort: true);
                    }

                    if (Peek() == ',')
                    {
                        Advance();
                        continue;
                    }

                    if (Peek() == ']')
                    {
                        int endLine = line, endCol = col;
                        Advance();
                        return new YamlSequenceNode(items, new SourceSpan(filePath, startLine, startCol, endLine, endCol), tag);
                    }

                    AddDiagnostic("yaml_syntax_error", $"Expected ',' or ']' in flow sequence, found '{Peek()}'.", PointSpan(), path, abort: true);
                }
            }
            finally
            {
                ExitContainer();
            }
        }

        private YamlMappingNode ParseFlowMapping(string path, string? tag)
        {
            int startLine = line, startCol = col;
            SourceSpan startSpan = PointSpan();
            EnterContainer(startSpan, path);
            CountNode(startSpan, path);
            Advance(); // consume '{'

            List<YamlMappingEntry> entries = [];
            Dictionary<string, YamlScalarNode> seenKeys = new(StringComparer.Ordinal);
            try
            {
                while (true)
                {
                    SkipFlowWhitespaceAndComments();
                    if (IsEof)
                    {
                        AddDiagnostic("yaml_syntax_error", "Unterminated flow mapping '{'.", startSpan, path, abort: true);
                    }

                    if (Peek() == '}')
                    {
                        int endLine = line, endCol = col;
                        Advance();
                        return new YamlMappingNode(entries, new SourceSpan(filePath, startLine, startCol, endLine, endCol), tag);
                    }

                    string? keyTag = ParseNodeProperties(inFlow: true, path);
                    SkipFlowWhitespaceAndComments();

                    if (Peek() is '[' or '{' or '?')
                    {
                        AddDiagnostic("yaml_complex_key_not_supported", "Complex keys in flow mappings are not supported.", PointSpan(), path, abort: true);
                    }

                    YamlScalarNode keyNode = Peek() switch
                    {
                        '"' => ParseDoubleQuotedScalar(path, keyTag),
                        '\'' => ParseSingleQuotedScalar(path, keyTag),
                        _ => ParseFlowPlainScalar(path, keyTag),
                    };

                    if (keyNode.Style == YamlScalarStyle.Plain && keyNode.Value.Length == 0)
                    {
                        AddDiagnostic("yaml_syntax_error", "Expected key in flow mapping.", PointSpan(), path, abort: true);
                    }

                    string entryPath = path + "/" + EscapeJsonPointer(keyNode.Value);
                    if (!options.AllowDuplicateKeys && seenKeys.TryGetValue(keyNode.Value, out YamlScalarNode? prevKey))
                    {
                        AddDiagnostic(
                            "yaml_duplicate_key",
                            $"Duplicate mapping key '{keyNode.Value}'.",
                            keyNode.Span,
                            entryPath,
                            prevKey.Span,
                            entryPath);
                    }
                    else
                    {
                        seenKeys.TryAdd(keyNode.Value, keyNode);
                    }

                    SkipFlowWhitespaceAndComments();
                    if (IsEof || Peek() != ':')
                    {
                        AddDiagnostic("yaml_syntax_error", "Expected ':' after key in flow mapping.", PointSpan(), entryPath, abort: true);
                    }
                    Advance(); // ':'
                    SourceSpan afterColonSpan = PointSpan();

                    SkipFlowWhitespaceAndComments();
                    YamlNode valueNode;
                    if (!IsEof && Peek() is ',' or '}')
                    {
                        CountNode(afterColonSpan, entryPath);
                        valueNode = new YamlScalarNode(string.Empty, YamlScalarStyle.Plain, afterColonSpan);
                    }
                    else
                    {
                        valueNode = ParseFlowNode(entryPath);
                    }

                    SourceSpan entrySpan = new(
                        filePath,
                        keyNode.Span.StartLine,
                        keyNode.Span.StartColumn,
                        valueNode.Span.EndLine,
                        valueNode.Span.EndColumn);
                    entries.Add(new YamlMappingEntry(keyNode, valueNode, entrySpan));

                    SkipFlowWhitespaceAndComments();
                    if (IsEof)
                    {
                        AddDiagnostic("yaml_syntax_error", "Unterminated flow mapping '{'.", startSpan, path, abort: true);
                    }

                    if (Peek() == ',')
                    {
                        Advance();
                        continue;
                    }

                    if (Peek() == '}')
                    {
                        int endLine = line, endCol = col;
                        Advance();
                        return new YamlMappingNode(entries, new SourceSpan(filePath, startLine, startCol, endLine, endCol), tag);
                    }

                    AddDiagnostic("yaml_syntax_error", $"Expected ',' or '}}' in flow mapping, found '{Peek()}'.", PointSpan(), path, abort: true);
                }
            }
            finally
            {
                ExitContainer();
            }
        }

        private YamlNode ParseFlowNode(string path)
        {
            SkipFlowWhitespaceAndComments();
            string? tag = ParseNodeProperties(inFlow: true, path);
            SkipFlowWhitespaceAndComments();

            if (IsEof)
            {
                AddDiagnostic("yaml_syntax_error", "Unexpected end of input inside flow collection.", PointSpan(), path, abort: true);
            }

            char c = Peek();
            if (c == '[')
                return ParseFlowSequence(path, tag);
            if (c == '{')
                return ParseFlowMapping(path, tag);
            if (c == '"')
                return ParseDoubleQuotedScalar(path, tag);
            if (c == '\'')
                return ParseSingleQuotedScalar(path, tag);
            if (c is '@' or '`' or '%' or '|' or '>' or ']' or '}' or ',')
            {
                AddDiagnostic("yaml_syntax_error", $"Unexpected token '{c}' in flow context.", PointSpan(), path, abort: true);
            }

            return ParseFlowPlainScalar(path, tag);
        }

        private YamlScalarNode ParseFlowPlainScalar(string path, string? tag)
        {
            int startLine = line, startCol = col;
            int endLine = startLine, endCol = startCol;
            StringBuilder sb = new();

            ReadPlainSegment(sb, inFlow: true, ref endLine, ref endCol);

            while (!IsEof && Peek() == '\n')
            {
                Cursor checkpoint = Save();
                int blankLines = 0;
                while (!IsEof)
                {
                    if (Peek() == '\n')
                    {
                        Advance();
                        blankLines++;
                        SkipHorizontalWhitespace();
                        continue;
                    }
                    if (Peek() == '#')
                    {
                        SkipCommentToLineEnd();
                        continue;
                    }
                    break;
                }

                if (IsEof || Peek() is ',' or '[' or ']' or '{' or '}' or ':')
                {
                    Restore(checkpoint);
                    break;
                }

                if (blankLines <= 1)
                    sb.Append(' ');
                else
                    sb.Append('\n', blankLines - 1);

                ReadPlainSegment(sb, inFlow: true, ref endLine, ref endCol);
            }

            SourceSpan span = new(filePath, startLine, startCol, endLine, endCol);
            CountNode(span, path);
            return new YamlScalarNode(sb.ToString(), YamlScalarStyle.Plain, span, tag);
        }

        private void SkipFlowWhitespaceAndComments()
        {
            while (!IsEof)
            {
                char c = Peek();
                if (c is ' ' or '\t' or '\n')
                {
                    Advance();
                    continue;
                }

                if (c == '#')
                {
                    SkipCommentToLineEnd();
                    continue;
                }

                break;
            }
        }

        private static int FindCommentIndex(string lineText)
        {
            for (int i = 0; i < lineText.Length; i++)
            {
                if (lineText[i] == '#' && (i == 0 || lineText[i - 1] is ' ' or '\t'))
                    return i;
            }
            return -1;
        }
    }
}
