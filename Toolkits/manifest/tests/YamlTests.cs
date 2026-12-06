// SPDX-License-Identifier: MIT
using System.Diagnostics;
using System.Text;
using System.Text.Json;
using Dumplings.ManifestSdk;

internal static class YamlTests
{
    public static async Task<int> RunAllAsync(string cli)
    {
        int passed = 0;

        passed += RunEncodingTests();
        passed += RunDuplicateKeyTests();
        passed += RunScalarAndTypingTests();
        passed += RunSyntaxFeatureTests();
        passed += RunAnchorAndAliasTests();
        passed += RunMalformedYamlSpanTests();
        passed += RunBoundsTests();
        passed += RunManifestPipelineTests();
        passed += await RunCliYamlTestsAsync(cli);

        return passed;
    }

    private static int RunEncodingTests()
    {
        int count = 0;
        const string sample = "PackageIdentifier: Example.App\nPackageName: \u00C9chantillon \u4E2D\u6587 \U0001F600\nPackageVersion: 1.0\n";

        // UTF-8 without BOM
        byte[] utf8 = new UTF8Encoding(false).GetBytes(sample);
        YamlParseResult rUtf8 = YamlParser.Parse(utf8, "utf8.yaml");
        Require(rUtf8.IsSuccess && rUtf8.DetectedEncoding == "utf-8", "UTF-8 parse failed");
        AssertScalar(rUtf8, "/PackageName", "\u00C9chantillon \u4E2D\u6587 \U0001F600");
        count++;

        // UTF-8 with BOM
        byte[] utf8Bom = [0xEF, 0xBB, 0xBF, .. utf8];
        YamlParseResult rUtf8Bom = YamlParser.Parse(utf8Bom, "utf8-bom.yaml");
        Require(rUtf8Bom.IsSuccess && rUtf8Bom.DetectedEncoding == "utf-8-bom", "UTF-8 BOM parse failed");
        YamlMappingNode mapBom = (YamlMappingNode)rUtf8Bom.Root!;
        Require(mapBom.Entries[0].Key.Span == new SourceSpan("utf8-bom.yaml", 1, 1, 1, 17), $"UTF-8 BOM span shifted: {mapBom.Entries[0].Key.Span}");
        count++;

        // UTF-16 LE with BOM
        byte[] utf16Le = [0xFF, 0xFE, .. Encoding.Unicode.GetBytes(sample)];
        YamlParseResult rUtf16Le = YamlParser.Parse(utf16Le, "utf16le.yaml");
        Require(rUtf16Le.IsSuccess && rUtf16Le.DetectedEncoding == "utf-16le", "UTF-16 LE BOM parse failed");
        AssertScalar(rUtf16Le, "/PackageName", "\u00C9chantillon \u4E2D\u6587 \U0001F600");
        count++;

        // UTF-16 BE with BOM
        byte[] utf16Be = [0xFE, 0xFF, .. Encoding.BigEndianUnicode.GetBytes(sample)];
        YamlParseResult rUtf16Be = YamlParser.Parse(utf16Be, "utf16be.yaml");
        Require(rUtf16Be.IsSuccess && rUtf16Be.DetectedEncoding == "utf-16be", "UTF-16 BE BOM parse failed");
        AssertScalar(rUtf16Be, "/PackageName", "\u00C9chantillon \u4E2D\u6587 \U0001F600");
        count++;

        // UTF-16 LE and BE without BOM (YAML 1.2 §5.2)
        YamlParseResult rUtf16LeNoBom = YamlParser.Parse(Encoding.Unicode.GetBytes("Key: value\n"), "utf16le-nobom.yaml");
        Require(rUtf16LeNoBom.IsSuccess && rUtf16LeNoBom.DetectedEncoding == "utf-16le", "UTF-16 LE without BOM failed");
        AssertScalar(rUtf16LeNoBom, "/Key", "value");
        YamlParseResult rUtf16BeNoBom = YamlParser.Parse(Encoding.BigEndianUnicode.GetBytes("Key: value\n"), "utf16be-nobom.yaml");
        Require(rUtf16BeNoBom.IsSuccess && rUtf16BeNoBom.DetectedEncoding == "utf-16be", "UTF-16 BE without BOM failed");
        AssertScalar(rUtf16BeNoBom, "/Key", "value");
        count++;

        // UTF-32 LE/BE with BOM (must not be misread as UTF-16 LE!)
        byte[] utf32Le = [0xFF, 0xFE, 0x00, 0x00, .. new UTF32Encoding(false, false).GetBytes("Key: val\n")];
        YamlParseResult rUtf32Le = YamlParser.Parse(utf32Le, "utf32le.yaml");
        Require(rUtf32Le.IsSuccess && rUtf32Le.DetectedEncoding == "utf-32le", "UTF-32 LE BOM parse failed");
        AssertScalar(rUtf32Le, "/Key", "val");
        count++;

        // CRLF, LF, CR produce identical 1-based line & column spans
        YamlParseResult rLf = YamlParser.Parse("First: 1\nSecond: 2\n", "line.yaml");
        YamlParseResult rCrLf = YamlParser.Parse("First: 1\r\nSecond: 2\r\n", "line.yaml");
        YamlParseResult rCr = YamlParser.Parse("First: 1\rSecond: 2\r", "line.yaml");
        var spanLf = ((YamlMappingNode)rLf.Root!).Entries[1].Value.Span;
        var spanCrLf = ((YamlMappingNode)rCrLf.Root!).Entries[1].Value.Span;
        var spanCr = ((YamlMappingNode)rCr.Root!).Entries[1].Value.Span;
        SourceSpan expectedSecondVal = new("line.yaml", 2, 9, 2, 9);
        Require(spanLf == expectedSecondVal && spanCrLf == expectedSecondVal && spanCr == expectedSecondVal,
            $"Line ending spans differed: LF={spanLf}, CRLF={spanCrLf}, CR={spanCr}");
        count++;

        // Invalid UTF-8 bytes
        YamlParseResult rBadUtf8 = YamlParser.Parse([(byte)'a', (byte)':', (byte)' ', 0xFF, 0xFE], "bad.yaml");
        Require(!rBadUtf8.IsSuccess && rBadUtf8.Diagnostics[0].Code == "yaml_encoding_error", "Invalid UTF-8 not rejected");
        count++;

        // Odd-length UTF-16
        YamlParseResult rOddUtf16 = YamlParser.Parse([0xFF, 0xFE, (byte)'a', 0x00, (byte)'b'], "odd.yaml");
        Require(!rOddUtf16.IsSuccess && rOddUtf16.Diagnostics[0].Code == "yaml_encoding_error", "Odd UTF-16 not rejected");
        count++;

        // Unpaired surrogate in string input & in double-quoted escape
        YamlParseResult rSurrogate = YamlParser.Parse("Key: a\nBad: \uD800\n", "sur.yaml");
        Require(!rSurrogate.IsSuccess && rSurrogate.Diagnostics[0].Code == "yaml_encoding_error" &&
            rSurrogate.Diagnostics[0].Span.StartLine == 2 && rSurrogate.Diagnostics[0].Span.StartColumn == 6,
            $"Unpaired surrogate diagnostic mismatch: {rSurrogate.Diagnostics.FirstOrDefault()}");

        YamlParseResult rEscSurrogate = YamlParser.Parse("Key: \"\\uD800\"\n", "sur-esc.yaml");
        Require(!rEscSurrogate.IsSuccess && rEscSurrogate.Diagnostics[0].Code == "yaml_encoding_error" &&
            rEscSurrogate.Diagnostics[0].Span.StartLine == 1 && rEscSurrogate.Diagnostics[0].Span.StartColumn == 7,
            $"Escaped unpaired surrogate mismatch: {rEscSurrogate.Diagnostics.FirstOrDefault()}");
        count++;

        // Disallowed control character (NUL inside UTF-8)
        YamlParseResult rNul = YamlParser.Parse("Key: ok\nBad: a\0b\n", "nul.yaml");
        Require(!rNul.IsSuccess && rNul.Diagnostics[0].Code == "yaml_encoding_error" &&
            rNul.Diagnostics[0].Span.StartLine == 2 && rNul.Diagnostics[0].Span.StartColumn == 7,
            $"NUL char diagnostic mismatch: {rNul.Diagnostics.FirstOrDefault()}");
        count++;

        return count;
    }

    private static int RunDuplicateKeyTests()
    {
        int count = 0;

        // Root duplicate key with exact line/column & relatedSpan
        string dupRoot = "PackageIdentifier: Example.App\nPackageVersion: 1.0\nPackageVersion: 2.0\n";
        YamlParseResult r1 = YamlParser.Parse(dupRoot, "dup.yaml");
        Require(!r1.IsSuccess && r1.Diagnostics.Count == 1, "Expected 1 duplicate key diagnostic");
        YamlDiagnostic d1 = r1.Diagnostics[0];
        Require(d1.Code == "yaml_duplicate_key" && d1.Path == "/PackageVersion" &&
            d1.Span == new SourceSpan("dup.yaml", 3, 1, 3, 14) &&
            d1.RelatedSpan == new SourceSpan("dup.yaml", 2, 1, 2, 14),
            $"Duplicate key span mismatch: {d1}");
        count++;

        // Duplicate key where second is quoted
        string dupQuoted = "PackageVersion: 1.0\n\"PackageVersion\": 2.0\n";
        YamlParseResult r2 = YamlParser.Parse(dupQuoted, "dup-q.yaml");
        Require(!r2.IsSuccess && r2.Diagnostics[0].Code == "yaml_duplicate_key" &&
            r2.Diagnostics[0].Span.StartLine == 2 && r2.Diagnostics[0].RelatedSpan!.StartLine == 1,
            "Quoted duplicate key not detected");
        count++;

        // Nested duplicate key inside sequence item
        string dupNested = "Installers:\n- Architecture: x64\n  InstallerSwitches:\n    Silent: /s\n    Silent: /q\n";
        YamlParseResult r3 = YamlParser.Parse(dupNested, "dup-nested.yaml");
        Require(!r3.IsSuccess && r3.Diagnostics[0].Code == "yaml_duplicate_key" &&
            r3.Diagnostics[0].Path == "/Installers/0/InstallerSwitches/Silent" &&
            r3.Diagnostics[0].Span == new SourceSpan("dup-nested.yaml", 5, 5, 5, 10) &&
            r3.Diagnostics[0].RelatedSpan == new SourceSpan("dup-nested.yaml", 4, 5, 4, 10),
            $"Nested duplicate key mismatch: {r3.Diagnostics[0]}");
        count++;

        // Flow mapping duplicate key
        string dupFlow = "InstallerSwitches: { Silent: /s, Silent: /q }\n";
        YamlParseResult r4 = YamlParser.Parse(dupFlow, "dup-flow.yaml");
        Require(!r4.IsSuccess && r4.Diagnostics[0].Code == "yaml_duplicate_key" &&
            r4.Diagnostics[0].Span.StartLine == 1 && r4.Diagnostics[0].Span.StartColumn == 34 &&
            r4.Diagnostics[0].RelatedSpan!.StartColumn == 22,
            $"Flow duplicate key mismatch: {r4.Diagnostics[0]}");
        count++;

        // Distinct casing is NOT a duplicate key (left for WinGet schema casing check)
        YamlParseResult rCase = YamlParser.Parse("Name: one\nname: two\n", "case.yaml");
        Require(rCase.IsSuccess, "Case-distinct keys should not trigger duplicate key error");
        count++;

        return count;
    }

    private static int RunScalarAndTypingTests()
    {
        int count = 0;

        string wingetYaml = """
            PackageIdentifier: Example.Scalars
            PackageVersion: 1.0
            QuotedVersion: "1.0"
            LeadingZeroPlain: 0123
            LeadingZeroQuoted: '0123'
            MinimumOSVersion: 10.0.0.0
            ReleaseDate: 2024-02-29
            PackageName: true
            QuotedBoolString: "true"
            AllowedMarkets:
            - NO
            - US
            InstallerAbortsTerminal: true
            InstallLocationRequired: False
            RequireExplicitUpgrade: TRUE
            DisplayInstallWarnings: "true"
            DownloadCommandProhibited: yes
            ArchiveBinariesDependOnPath: ~
            InstallerSuccessCodes:
            - 1641
            - -2147483648
            - 4294967295
            - 0x0BC2
            - "1641"
            ExpectedReturnCodes:
            - InstallerReturnCode: -1073741819
              ReturnResponse: custom
            EmptyValue:
            NullTilde: ~
            NullWord: null
            QuotedNull: "null"
            QuotedEmpty: ""
            ExplicitStr: !!str 42
            ExplicitBool: !!bool true
            ExplicitIntHex: !!int 0x20
            ExplicitIntOct: !!int 0o10
            ExplicitNull: !!null ~
            """;

        YamlManifestDocument doc = ManifestYamlLoader.ParseDocument(wingetYaml, "scalars.yaml");
        Require(doc.IsValid && doc.Json.HasValue, $"WinGet scalar test failed: {string.Join("; ", doc.Diagnostics)}");
        JsonElement root = doc.Json!.Value;

        // Numeric-looking and boolean-looking strings stay strings in WinGet manifest mode
        Require(root.GetProperty("PackageVersion").ValueKind == JsonValueKind.String && root.GetProperty("PackageVersion").GetString() == "1.0", "Unquoted 1.0 must stay string");
        Require(root.GetProperty("QuotedVersion").ValueKind == JsonValueKind.String && root.GetProperty("QuotedVersion").GetString() == "1.0", "Quoted 1.0 must stay string");
        Require(root.GetProperty("LeadingZeroPlain").ValueKind == JsonValueKind.String && root.GetProperty("LeadingZeroPlain").GetString() == "0123", "Unquoted 0123 must stay string");
        Require(root.GetProperty("LeadingZeroQuoted").ValueKind == JsonValueKind.String && root.GetProperty("LeadingZeroQuoted").GetString() == "0123", "Quoted '0123' must stay string");
        Require(root.GetProperty("ReleaseDate").ValueKind == JsonValueKind.String && root.GetProperty("ReleaseDate").GetString() == "2024-02-29", "ISO date must stay string");
        Require(root.GetProperty("PackageName").ValueKind == JsonValueKind.String && root.GetProperty("PackageName").GetString() == "true", "Non-boolean field plain true must stay string");
        Require(root.GetProperty("QuotedBoolString").ValueKind == JsonValueKind.String && root.GetProperty("QuotedBoolString").GetString() == "true", "Quoted true must stay string");
        Require(root.GetProperty("AllowedMarkets")[0].ValueKind == JsonValueKind.String && root.GetProperty("AllowedMarkets")[0].GetString() == "NO", "YAML 1.2 NO must stay string");
        count++;

        // Typed WinGet boolean fields
        Require(root.GetProperty("InstallerAbortsTerminal").ValueKind == JsonValueKind.True, "Unquoted true on boolean field");
        Require(root.GetProperty("InstallLocationRequired").ValueKind == JsonValueKind.False, "Unquoted False on boolean field");
        Require(root.GetProperty("RequireExplicitUpgrade").ValueKind == JsonValueKind.True, "Unquoted TRUE on boolean field");
        Require(root.GetProperty("DisplayInstallWarnings").ValueKind == JsonValueKind.String && root.GetProperty("DisplayInstallWarnings").GetString() == "true", "Quoted \"true\" on boolean field must stay string");
        Require(root.GetProperty("DownloadCommandProhibited").ValueKind == JsonValueKind.String && root.GetProperty("DownloadCommandProhibited").GetString() == "yes", "YAML 1.1 'yes' on boolean field must stay string");
        Require(root.GetProperty("ArchiveBinariesDependOnPath").ValueKind == JsonValueKind.Null, "~ on boolean field must be null");
        count++;

        // Typed WinGet integer fields
        JsonElement codes = root.GetProperty("InstallerSuccessCodes");
        Require(codes[0].ValueKind == JsonValueKind.Number && codes[0].GetInt64() == 1641, "Positive int code");
        Require(codes[1].ValueKind == JsonValueKind.Number && codes[1].GetInt64() == -2147483648L, "Negative int code");
        Require(codes[2].ValueKind == JsonValueKind.Number && codes[2].GetInt64() == 4294967295L, "Large int64 code");
        Require(codes[3].ValueKind == JsonValueKind.Number && codes[3].GetInt64() == 3010L, "Hex int code");
        Require(codes[4].ValueKind == JsonValueKind.String && codes[4].GetString() == "1641", "Quoted integer in codes must stay string");
        Require(root.GetProperty("ExpectedReturnCodes")[0].GetProperty("InstallerReturnCode").GetInt64() == -1073741819L, "InstallerReturnCode int");
        count++;

        // Null vs quoted null & explicit tags
        Require(root.GetProperty("EmptyValue").ValueKind == JsonValueKind.Null, "Empty value is null");
        Require(root.GetProperty("NullTilde").ValueKind == JsonValueKind.Null, "~ is null");
        Require(root.GetProperty("NullWord").ValueKind == JsonValueKind.Null, "null is null");
        Require(root.GetProperty("QuotedNull").ValueKind == JsonValueKind.String && root.GetProperty("QuotedNull").GetString() == "null", "Quoted null is string");
        Require(root.GetProperty("QuotedEmpty").ValueKind == JsonValueKind.String && root.GetProperty("QuotedEmpty").GetString() == "", "Quoted empty is empty string");
        Require(root.GetProperty("ExplicitStr").ValueKind == JsonValueKind.String && root.GetProperty("ExplicitStr").GetString() == "42", "!!str tag");
        Require(root.GetProperty("ExplicitBool").ValueKind == JsonValueKind.True, "!!bool tag");
        Require(root.GetProperty("ExplicitIntHex").GetInt64() == 32, "!!int hex tag");
        Require(root.GetProperty("ExplicitIntOct").GetInt64() == 8, "!!int oct tag");
        Require(root.GetProperty("ExplicitNull").ValueKind == JsonValueKind.Null, "!!null tag");
        count++;

        // YAML 1.2 Core Schema mode: quoted vs unquoted scalars
        string coreYaml = "q1: \"1.0\"\nq2: '0123'\nq3: \"true\"\nb: true\ni: 42\nf: 1.5\nn: ~\ny: yes\n";
        YamlParseResult coreParsed = YamlParser.Parse(coreYaml, "core.yaml");
        JsonElement? coreJson = coreParsed.ToJsonElement(out _, out var convDiags, YamlScalarResolutionMode.YamlCore);
        Require(convDiags.Count == 0 && coreJson.HasValue, "Core mode conversion failed");
        Require(coreJson!.Value.GetProperty("q1").ValueKind == JsonValueKind.String && coreJson.Value.GetProperty("q1").GetString() == "1.0", "Core quoted float");
        Require(coreJson.Value.GetProperty("q2").ValueKind == JsonValueKind.String && coreJson.Value.GetProperty("q2").GetString() == "0123", "Core quoted leading-zero");
        Require(coreJson.Value.GetProperty("q3").ValueKind == JsonValueKind.String && coreJson.Value.GetProperty("q3").GetString() == "true", "Core quoted bool");
        Require(coreJson.Value.GetProperty("b").ValueKind == JsonValueKind.True, "Core unquoted bool");
        Require(coreJson.Value.GetProperty("i").GetInt64() == 42, "Core unquoted int");
        Require(coreJson.Value.GetProperty("f").GetDecimal() == 1.5m, "Core unquoted float");
        Require(coreJson.Value.GetProperty("n").ValueKind == JsonValueKind.Null, "Core unquoted null");
        Require(coreJson.Value.GetProperty("y").ValueKind == JsonValueKind.String && coreJson.Value.GetProperty("y").GetString() == "yes", "Core YAML 1.2 yes is string");
        count++;

        // Invalid explicit tags
        YamlManifestDocument badTagInt = ManifestYamlLoader.ParseDocument("Code: !!int notanumber\n", "bad-tag.yaml");
        Require(!badTagInt.IsValid && badTagInt.Diagnostics[0].Code == "yaml_invalid_tag", "Invalid !!int tag not rejected");
        YamlParseResult unknownTag = YamlParser.Parse("Key: !custom val\n", "custom-tag.yaml");
        Require(!unknownTag.IsSuccess && unknownTag.Diagnostics[0].Code == "yaml_invalid_tag", "Custom tag not rejected");
        count++;

        return count;
    }

    private static int RunSyntaxFeatureTests()
    {
        int count = 0;

        string richYaml = """
            %YAML 1.2
            # Created with YamlCreate.ps1
            # yaml-language-server: $schema=https://aka.ms/winget-manifest.installer.1.28.0.schema.json
            ---
            Url: https://example.com:8443/dl?a=1&b=2#section
            Math: 2 * 3 = 6 # trailing comment
            Language: C#
            SingleQuoted: 'C:\Program Files\It''s Here'
            DoubleQuoted: "Line1\nLine2\t\x41\u00E9\uD83D\uDE00\U0001F600"
            EscapedLineBreak: "Hello \
              World"
            MultiLinePlain: first line
              second line

              third paragraph
            LiteralClip: |
              line one
              line two
            LiteralStrip: |-
              stripped
            LiteralKeep: |+
              kept

            LiteralExplicitIndent: |2
                indented two
              flush
            LiteralEmpty: |
            FoldedClip: >
              folded
              paragraph

              next line
            FlowList: [ "a", 'b', c, ]
            FlowEmpty: []
            FlowMapEmpty: {}
            FlowMap: {"k1":1, k2: two, k3: , url: https://example.com:8443/x}
            NestedSeq:
            - - inner1
              - inner2
            ...
            """;

        YamlParseResult parsed = YamlParser.Parse(richYaml, "rich.yaml");
        Require(parsed.IsSuccess, $"Rich YAML failed: {string.Join("; ", parsed.Diagnostics)}");
        Require(parsed.SchemaHeader == "https://aka.ms/winget-manifest.installer.1.28.0.schema.json" && parsed.SchemaHeaderLine == 3,
            $"Schema header mismatch: {parsed.SchemaHeader} @ {parsed.SchemaHeaderLine}");
        AssertScalar(parsed, "/Url", "https://example.com:8443/dl?a=1&b=2#section");
        AssertScalar(parsed, "/Math", "2 * 3 = 6");
        AssertScalar(parsed, "/Language", "C#");
        AssertScalar(parsed, "/SingleQuoted", @"C:\Program Files\It's Here");
        AssertScalar(parsed, "/DoubleQuoted", "Line1\nLine2\tA\u00E9\U0001F600\U0001F600");
        AssertScalar(parsed, "/EscapedLineBreak", "Hello World");
        AssertScalar(parsed, "/MultiLinePlain", "first line second line\nthird paragraph");
        AssertScalar(parsed, "/LiteralClip", "line one\nline two\n");
        AssertScalar(parsed, "/LiteralStrip", "stripped");
        AssertScalar(parsed, "/LiteralKeep", "kept\n\n");
        AssertScalar(parsed, "/LiteralExplicitIndent", "  indented two\nflush\n");
        AssertScalar(parsed, "/LiteralEmpty", "");
        AssertScalar(parsed, "/FoldedClip", "folded paragraph\nnext line\n");
        count++;

        JsonElement? json = parsed.ToJsonElement(out YamlSourceMap map, out var convDiags);
        Require(convDiags.Count == 0 && json.HasValue, "Rich YAML JSON conversion failed");
        Require(json!.Value.GetProperty("FlowList").GetArrayLength() == 3, "FlowList length");
        Require(json.Value.GetProperty("FlowEmpty").GetArrayLength() == 0, "FlowEmpty length");
        Require(json.Value.GetProperty("FlowMapEmpty").ValueKind == JsonValueKind.Object &&
            json.Value.GetProperty("FlowMapEmpty").EnumerateObject().Count() == 0, "FlowMapEmpty object");
        Require(json.Value.GetProperty("FlowMap").GetProperty("k1").GetString() == "1" &&
            json.Value.GetProperty("FlowMap").GetProperty("k3").ValueKind == JsonValueKind.Null &&
            json.Value.GetProperty("FlowMap").GetProperty("url").GetString() == "https://example.com:8443/x", "FlowMap values");
        Require(json.Value.GetProperty("NestedSeq")[0][1].GetString() == "inner2", "NestedSeq item");
        Require(map.GetKeySpan("/Url") == new SourceSpan("rich.yaml", 5, 1, 5, 3), $"SourceMap key span mismatch: {map.GetKeySpan("/Url")}");
        Require(map.GetSpan("/Url") == new SourceSpan("rich.yaml", 5, 6, 5, 48), $"SourceMap value span mismatch: {map.GetSpan("/Url")}");
        count++;

        // Parallel thread safety
        Parallel.For(0, 16, _ =>
        {
            YamlParseResult r = YamlParser.Parse(richYaml, "rich.yaml");
            Require(r.IsSuccess && r.NodeCount == parsed.NodeCount, "Concurrent parse mismatch");
        });
        count++;

        return count;
    }

    private static int RunAnchorAndAliasTests()
    {
        int count = 0;

        // Anchor on block value
        YamlParseResult rAnchor = YamlParser.Parse("Base: &defaults\n  Scope: machine\n", "anchor.yaml");
        Require(!rAnchor.IsSuccess && rAnchor.Diagnostics[0].Code == "yaml_anchor_not_supported" &&
            rAnchor.Diagnostics[0].Span == new SourceSpan("anchor.yaml", 1, 7, 1, 15),
            $"Anchor diagnostic mismatch: {rAnchor.Diagnostics.FirstOrDefault()}");
        count++;

        // Alias in block value
        YamlParseResult rAlias = YamlParser.Parse("First: ok\nSecond: *defaults\n", "alias.yaml");
        Require(!rAlias.IsSuccess && rAlias.Diagnostics[0].Code == "yaml_alias_not_supported" &&
            rAlias.Diagnostics[0].Span == new SourceSpan("alias.yaml", 2, 9, 2, 17),
            $"Alias diagnostic mismatch: {rAlias.Diagnostics.FirstOrDefault()}");
        count++;

        // Alias in flow sequence
        YamlParseResult rFlowAlias = YamlParser.Parse("Items: [a, *ref]\n", "flow-alias.yaml");
        Require(!rFlowAlias.IsSuccess && rFlowAlias.Diagnostics[0].Code == "yaml_alias_not_supported" &&
            rFlowAlias.Diagnostics[0].Span == new SourceSpan("flow-alias.yaml", 1, 12, 1, 15),
            $"Flow alias diagnostic mismatch: {rFlowAlias.Diagnostics.FirstOrDefault()}");
        count++;

        // Quoted "&anchor" and "*alias" are valid literal strings!
        YamlParseResult rQuoted = YamlParser.Parse("A: \"&notAnAnchor\"\nB: '*notAnAlias'\n", "quoted-sigils.yaml");
        Require(rQuoted.IsSuccess, "Quoted &/* should be valid strings");
        AssertScalar(rQuoted, "/A", "&notAnAnchor");
        AssertScalar(rQuoted, "/B", "*notAnAlias");
        count++;

        return count;
    }

    private static int RunMalformedYamlSpanTests()
    {
        int count = 0;

        foreach (var (name, yaml, expectedCode, expectedLine, expectedCol) in new (string, string, string, int, int)[]
        {
            ("unterminated double quote", "Key: ok\nBad: \"unterminated\n", "yaml_syntax_error", 2, 6),
            ("unterminated single quote", "Key: ok\nBad: 'unterminated\n", "yaml_syntax_error", 2, 6),
            ("invalid escape sequence", "Key: \"bad\\q\"\n", "yaml_syntax_error", 1, 10),
            ("tab indentation", "Parent:\n\tChild: 1\n", "yaml_syntax_error", 2, 1),
            ("tab after spaces indentation", "Parent:\n  \tChild: 1\n", "yaml_syntax_error", 2, 3),
            ("misaligned mapping indentation", "First: 1\n  Second: 2\n", "yaml_syntax_error", 2, 3),
            ("unclosed flow sequence", "List: [1, 2\n", "yaml_syntax_error", 1, 7),
            ("unclosed flow mapping", "Map: {a: 1\n", "yaml_syntax_error", 1, 6),
            ("inline nested block mapping", "A: B: C\n", "yaml_syntax_error", 1, 4),
            ("inline block sequence on key line", "A: - item\n", "yaml_syntax_error", 1, 4),
            ("reserved @ indicator", "Key: @invalid\n", "yaml_syntax_error", 1, 6),
            ("reserved backtick indicator", "Key: `invalid\n", "yaml_syntax_error", 1, 6),
            ("multiple YAML documents", "Key: 1\n---\nKey: 2\n", "yaml_multiple_documents", 2, 1),
            ("explicit complex key", "? key\n: val\n", "yaml_complex_key_not_supported", 1, 1),
            ("invalid block scalar header", "Notes: |x\n  text\n", "yaml_syntax_error", 1, 9),
            ("trailing content after quote", "Key: \"ok\" extra\n", "yaml_syntax_error", 1, 11),
        })
        {
            YamlParseResult res = YamlParser.Parse(yaml, "bad.yaml");
            Require(!res.IsSuccess && res.Diagnostics.Count > 0, $"{name}: expected parse failure");
            YamlDiagnostic diag = res.Diagnostics[0];
            Require(diag.Code == expectedCode && diag.Span.StartLine == expectedLine && diag.Span.StartColumn == expectedCol,
                $"{name}: expected {expectedCode} at ({expectedLine},{expectedCol}), got {diag.Code} at ({diag.Span.StartLine},{diag.Span.StartColumn}): {diag.Message}");
            count++;
        }

        // Non-mapping root rejected when RequireMappingRoot is true
        YamlManifestDocument seqRoot = ManifestYamlLoader.ParseDocument("- a\n- b\n", "seq-root.yaml");
        Require(!seqRoot.IsValid && seqRoot.Diagnostics[0].Code == "yaml_non_mapping_root", "Sequence root should fail manifest loader");
        count++;

        return count;
    }

    private static int RunBoundsTests()
    {
        int count = 0;

        // MaxBytes boundary
        var byteOpts = new YamlParserOptions(MaxBytes: 16);
        Require(YamlParser.Parse("Key: 1234567890\n", "ok.yaml", byteOpts).IsSuccess, "Exact MaxBytes should pass");
        YamlParseResult tooLarge = YamlParser.Parse("Key: 12345678901\n", "big.yaml", byteOpts);
        Require(!tooLarge.IsSuccess && tooLarge.Diagnostics[0].Code == "yaml_input_too_large", "MaxBytes+1 should fail");
        count++;

        // MaxDepth boundary (flow nesting)
        var depthOpts = new YamlParserOptions(MaxDepth: 4);
        string depth4 = "a: [[[1]]]\n"; // root map (1) -> seq (2) -> seq (3) -> seq (4)
        Require(YamlParser.Parse(depth4, "d4.yaml", depthOpts).IsSuccess, "Exact MaxDepth flow should pass");
        string depth5 = "a: [[[[1]]]]\n";
        YamlParseResult deepFlow = YamlParser.Parse(depth5, "d5.yaml", depthOpts);
        Require(!deepFlow.IsSuccess && deepFlow.Diagnostics[0].Code == "yaml_depth_limit", "MaxDepth+1 flow should fail");
        count++;

        // MaxDepth boundary (block mapping nesting)
        string blockDepth5 = "a:\n  b:\n    c:\n      d:\n        e: 1\n";
        YamlParseResult deepBlock = YamlParser.Parse(blockDepth5, "bd5.yaml", depthOpts);
        Require(!deepBlock.IsSuccess && deepBlock.Diagnostics[0].Code == "yaml_depth_limit", "MaxDepth+1 block should fail");
        count++;

        // MaxNodes boundary
        var nodeOpts = new YamlParserOptions(MaxNodes: 5);
        // 1 map + 2 keys + 2 values = 5 nodes
        Require(YamlParser.Parse("a: 1\nb: 2\n", "n5.yaml", nodeOpts).IsSuccess, "Exact MaxNodes should pass");
        YamlParseResult tooManyNodes = YamlParser.Parse("a: 1\nb: 2\nc: 3\n", "n7.yaml", nodeOpts);
        Require(!tooManyNodes.IsSuccess && tooManyNodes.Diagnostics[0].Code == "yaml_node_limit", "MaxNodes exceeded should fail");
        count++;

        return count;
    }

    private static int RunManifestPipelineTests()
    {
        int count = 0;

        // 1. Singleton YAML end-to-end through DocumentSet -> AuthoredManifest -> AuthoredDocumentWriter
        string singletonYaml = """
            # yaml-language-server: $schema=https://aka.ms/winget-manifest.singleton.1.28.0.schema.json
            PackageIdentifier: Example.YamlSingleton
            PackageVersion: 1.0
            PackageLocale: en-US
            Publisher: Example Corp
            PackageName: Example App
            License: MIT
            ShortDescription: Bounded YAML parser test fixture.
            InstallerType: nullsoft
            Scope: machine
            InstallerAbortsTerminal: false
            InstallerSuccessCodes:
            - 1641
            - 3010
            Installers:
            - Architecture: x64
              InstallerUrl: https://example.invalid/setup-x64.exe
              InstallerSha256: AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
            ManifestType: singleton
            ManifestVersion: 1.28.0
            """;

        YamlManifestDocumentSetResult singleRes = ManifestYamlLoader.ParseDocuments(
            [new YamlDocumentInput("Example.YamlSingleton.yaml", Text: singletonYaml)]);
        Require(singleRes.IsParsed, $"Singleton YAML parse failed: {string.Join("; ", singleRes.ParseDiagnostics)}");
        Require(singleRes.ValidateDocumentSet().Count == 0, "Singleton YAML DocumentSet validation failed");
        YamlAuthoredManifestProjection singleProj = singleRes.ProjectAuthoredModel();
        Require(singleProj.Model is not null && singleProj.Diagnostics.Count == 0, "Singleton YAML projection failed");
        Require(singleProj.Model!.PackageVersion == "1.0" && singleProj.Model.SourceFormat == "Singleton", "Singleton YAML version/sourceFormat");
        Require(singleProj.Model.Installers[0].GetProperty("InstallerAbortsTerminal").ValueKind == JsonValueKind.False, "Singleton YAML bool field");
        Require(singleProj.Model.Installers[0].GetProperty("InstallerSuccessCodes")[0].GetInt64() == 1641, "Singleton YAML int field");
        JsonElement emitted = AuthoredDocumentWriter.Write(singleProj.Model);
        Require(emitted.GetArrayLength() == 3, "Singleton YAML compacted to 3 multi-file documents");
        count++;

        // 2. Multi-file directory on disk (valid + invalid located diagnostics)
        string tempDir = Path.Combine(Path.GetTempPath(), "dumplings-yaml-test-" + Guid.NewGuid().ToString("N"));
        try
        {
            Directory.CreateDirectory(tempDir);
            WriteMultiFileFixture(tempDir, localeVersion: "2.0");

            YamlManifestDocumentSetResult multiRes = ManifestYamlLoader.ParsePath(tempDir);
            Require(multiRes.IsParsed && multiRes.Documents.Count == 4, "Multi-file YAML directory parse failed");
            Require(multiRes.ValidateDocumentSet().Count == 0, "Multi-file YAML DocumentSet validation failed");
            YamlAuthoredManifestProjection multiProj = multiRes.ProjectAuthoredModel();
            Require(multiProj.Model is not null && multiProj.Diagnostics.Count == 0, "Multi-file YAML projection failed");
            Require(multiProj.Model!.PackageIdentifier == "Example.Multi" && multiProj.Model.PackageVersion == "2.0" &&
                multiProj.Model.Localizations.Count == 1, "Multi-file YAML model fields");
            count++;

            // Now introduce a version mismatch in locale.fr-FR.yaml and verify exact file + line + column span & relatedSpan!
            WriteMultiFileFixture(tempDir, localeVersion: "9.9");
            YamlManifestDocumentSetResult mismatchRes = ManifestYamlLoader.ParsePath(tempDir);
            Require(mismatchRes.IsParsed, "Mismatch fixture should parse cleanly as YAML");
            IReadOnlyList<LocatedDocumentSetDiagnostic> located = mismatchRes.ValidateDocumentSet();
            Require(located.Count == 1 && located[0].Code == "inconsistent_identity", $"Expected inconsistent_identity, got {located.Count}");
            LocatedDocumentSetDiagnostic issue = located[0];
            Require(issue.Span is not null && Path.GetFileName(issue.Span.FilePath) == "Example.Multi.locale.fr-FR.yaml" &&
                issue.Span.StartLine == 3 && issue.Span.StartColumn == 17,
                $"Mismatch span wrong: {issue.Span}");
            Require(issue.RelatedSpan is not null && Path.GetFileName(issue.RelatedSpan.FilePath) == "Example.Multi.yaml" &&
                issue.RelatedSpan.StartLine == 3 && issue.RelatedSpan.StartColumn == 17,
                $"Mismatch relatedSpan wrong: {issue.RelatedSpan}");
            count++;

            // Subdirectory inside manifest directory must fail with yaml_directory_error
            Directory.CreateDirectory(Path.Combine(tempDir, "nested"));
            YamlManifestDocumentSetResult subRes = ManifestYamlLoader.ParsePath(tempDir);
            Require(!subRes.IsParsed && subRes.ParseDiagnostics[0].Code == "yaml_directory_error", "Subdirectory should be rejected");
            count++;

            // File-on-disk encoding & MaxBytes checks (UTF-8 BOM, UTF-16 LE BOM, oversized file)
            string bomFile = Path.Combine(tempDir, "utf8-bom.yaml");
            File.WriteAllBytes(bomFile, [0xEF, 0xBB, 0xBF, .. new UTF8Encoding(false).GetBytes("PackageIdentifier: Example.Bom\n")]);
            YamlParseResult diskBom = YamlParser.ParseFile(bomFile);
            Require(diskBom.IsSuccess && diskBom.DetectedEncoding == "utf-8-bom", "ParseFile UTF-8 BOM");

            string utf16File = Path.Combine(tempDir, "utf16-le.yaml");
            File.WriteAllBytes(utf16File, [0xFF, 0xFE, .. Encoding.Unicode.GetBytes("PackageIdentifier: Example.Utf16\n")]);
            YamlParseResult diskUtf16 = YamlParser.ParseFile(utf16File);
            Require(diskUtf16.IsSuccess && diskUtf16.DetectedEncoding == "utf-16le", "ParseFile UTF-16 LE");

            YamlParseResult diskTooBig = YamlParser.ParseFile(bomFile, new YamlParserOptions(MaxBytes: 8));
            Require(!diskTooBig.IsSuccess && diskTooBig.Diagnostics[0].Code == "yaml_input_too_large", "ParseFile MaxBytes limit");
            count++;

            // Integration with OfflineJsonSchemaRegistry: quoted "true" caught as TypeMismatch with exact YAML source span!
            using JsonDocument miniSchemaDoc = JsonDocument.Parse("""
                {
                  "type": "object",
                  "properties": {
                    "PackageVersion": { "type": "string" },
                    "InstallerAbortsTerminal": { "type": "boolean" },
                    "InstallerSuccessCodes": { "type": "array", "items": { "type": "integer" } }
                  }
                }
                """);
            var registry = new OfflineJsonSchemaRegistry(new Dictionary<string, JsonElement>
            {
                ["urn:winget:test"] = miniSchemaDoc.RootElement,
            });
            YamlManifestDocument typedBad = ManifestYamlLoader.ParseDocument(
                "PackageVersion: 1.0\nInstallerAbortsTerminal: \"true\"\nInstallerSuccessCodes:\n- \"1641\"\n",
                "typed-bad.yaml");
            Require(typedBad.IsValid, "typed-bad.yaml should parse as valid YAML");
            JsonSchemaValidationResult schemaRes = registry.Validate("urn:winget:test", typedBad.Json!.Value, JsonSchemaPropertyPolicy.WinGet);
            Require(!schemaRes.IsValid && schemaRes.Diagnostics.Count == 2, $"Expected 2 schema type mismatches, got {schemaRes.Diagnostics.Count}");
            SourceSpan? boolSpan = typedBad.SourceMap.GetSpan("/InstallerAbortsTerminal");
            SourceSpan? codeSpan = typedBad.SourceMap.GetSpan("/InstallerSuccessCodes/0");
            Require(boolSpan == new SourceSpan("typed-bad.yaml", 2, 26, 2, 31), $"Quoted bool source span mismatch: {boolSpan}");
            Require(codeSpan == new SourceSpan("typed-bad.yaml", 4, 3, 4, 8), $"Quoted int source span mismatch: {codeSpan}");
            count++;
        }
        finally
        {
            if (Directory.Exists(tempDir))
                Directory.Delete(tempDir, recursive: true);
        }

        return count;
    }

    private static async Task<int> RunCliYamlTestsAsync(string cli)
    {
        int count = 0;

        string singletonYaml = """
            # yaml-language-server: $schema=https://aka.ms/winget-manifest.singleton.1.28.0.schema.json
            PackageIdentifier: Example.CliYaml
            PackageVersion: 01.02
            PackageLocale: en-US
            Publisher: Example
            PackageName: CliYaml
            License: MIT
            ShortDescription: CLI YAML test
            InstallerType: nullsoft
            Installers:
            - Architecture: x64
              InstallerUrl: https://example.invalid/app.exe
              InstallerSha256: AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
            ManifestType: singleton
            ManifestVersion: 1.28.0
            """;

        // 1. parse-yaml from stdin
        using (JsonDocument r = await InvokeCliAsync(cli, ["parse-yaml", "--file", "cli-single.yaml"], singletonYaml, 0))
        {
            Require(r.RootElement.GetProperty("status").GetString() == "valid", "parse-yaml status");
            Require(r.RootElement.GetProperty("documents")[0].GetProperty("PackageVersion").GetString() == "01.02", "parse-yaml numeric string preserved");
            Require(r.RootElement.GetProperty("files")[0].GetProperty("schemaHeaderLine").GetInt32() == 1, "parse-yaml schemaHeaderLine");
            count++;
        }

        // 2. validate-yaml from stdin (valid)
        using (JsonDocument r = await InvokeCliAsync(cli, ["validate-yaml", "--file", "cli-single.yaml"], singletonYaml, 0))
        {
            Require(r.RootElement.GetProperty("status").GetString() == "valid" &&
                r.RootElement.GetProperty("diagnostics").GetArrayLength() == 0, "validate-yaml valid");
            count++;
        }

        // 3. validate-yaml from stdin (malformed YAML with exact line/column span)
        using (JsonDocument r = await InvokeCliAsync(cli, ["validate-yaml", "--file", "broken.yaml"], "PackageIdentifier: A\nPackageIdentifier: B\n", 1))
        {
            Require(r.RootElement.GetProperty("status").GetString() == "invalid_yaml", "validate-yaml invalid_yaml status");
            JsonElement diag = r.RootElement.GetProperty("diagnostics")[0];
            Require(diag.GetProperty("code").GetString() == "yaml_duplicate_key" &&
                diag.GetProperty("span").GetProperty("filePath").GetString() == "broken.yaml" &&
                diag.GetProperty("span").GetProperty("startLine").GetInt32() == 2 &&
                diag.GetProperty("relatedSpan").GetProperty("startLine").GetInt32() == 1,
                $"CLI duplicate key diagnostic mismatch: {diag}");
            count++;
        }

        // 4. project-yaml-model & compact-yaml-document-set from directory on disk
        string tempDir = Path.Combine(Path.GetTempPath(), "dumplings-cli-yaml-" + Guid.NewGuid().ToString("N"));
        try
        {
            Directory.CreateDirectory(tempDir);
            WriteMultiFileFixture(tempDir, localeVersion: "2.0");

            using (JsonDocument r = await InvokeCliAsync(cli, ["validate-yaml", tempDir], "", 0))
            {
                Require(r.RootElement.GetProperty("status").GetString() == "valid", "CLI validate-yaml dir");
                count++;
            }

            using (JsonDocument r = await InvokeCliAsync(cli, ["project-yaml-model", tempDir], "", 0))
            {
                Require(r.RootElement.GetProperty("status").GetString() == "valid" &&
                    r.RootElement.GetProperty("model").GetProperty("packageIdentifier").GetString() == "Example.Multi",
                    "CLI project-yaml-model dir");
                count++;
            }

            using (JsonDocument r = await InvokeCliAsync(cli, ["compact-yaml-document-set", tempDir], "", 0))
            {
                Require(r.RootElement.GetProperty("status").GetString() == "valid" &&
                    r.RootElement.GetProperty("documents").GetArrayLength() == 4,
                    "CLI compact-yaml-document-set dir");
                count++;
            }

            // Directory with inconsistent version returns exit 1 with source span & relatedSpan
            WriteMultiFileFixture(tempDir, localeVersion: "3.0");
            using (JsonDocument r = await InvokeCliAsync(cli, ["validate-yaml", tempDir], "", 1))
            {
                Require(r.RootElement.GetProperty("status").GetString() == "invalid_document_set", "CLI validate-yaml mismatch status");
                JsonElement diag = r.RootElement.GetProperty("diagnostics")[0];
                Require(diag.GetProperty("code").GetString() == "inconsistent_identity" &&
                    diag.GetProperty("span").GetProperty("startLine").GetInt32() == 3 &&
                    diag.GetProperty("relatedSpan").GetProperty("startLine").GetInt32() == 3,
                    $"CLI mismatch span wrong: {diag}");
                count++;
            }
        }
        finally
        {
            if (Directory.Exists(tempDir))
                Directory.Delete(tempDir, recursive: true);
        }

        // 5. parse-yaml --mode core from stdin
        using (JsonDocument r = await InvokeCliAsync(cli, ["parse-yaml", "--mode", "core", "--file", "core.yaml"], "num: 42\nstr: \"42\"\nflag: true\n", 0))
        {
            JsonElement doc0 = r.RootElement.GetProperty("documents")[0];
            Require(doc0.GetProperty("num").GetInt64() == 42 &&
                doc0.GetProperty("str").ValueKind == JsonValueKind.String && doc0.GetProperty("str").GetString() == "42" &&
                doc0.GetProperty("flag").ValueKind == JsonValueKind.True,
                "CLI parse-yaml --mode core");
            count++;
        }

        // 6. Non-existent path returns exit 2 invalid_request
        using (JsonDocument r = await InvokeCliAsync(cli, ["validate-yaml", Path.Combine(Path.GetTempPath(), "does-not-exist-" + Guid.NewGuid().ToString("N"))], "", 2))
        {
            Require(r.RootElement.GetProperty("status").GetString() == "invalid_request", "CLI missing path exit 2");
            count++;
        }

        return count;
    }

    private static void WriteMultiFileFixture(string directory, string localeVersion)
    {
        File.WriteAllText(Path.Combine(directory, "Example.Multi.yaml"), """
            # yaml-language-server: $schema=https://aka.ms/winget-manifest.version.1.28.0.schema.json
            PackageIdentifier: Example.Multi
            PackageVersion: 2.0
            DefaultLocale: en-US
            ManifestType: version
            ManifestVersion: 1.28.0
            """, new UTF8Encoding(false));

        File.WriteAllText(Path.Combine(directory, "Example.Multi.installer.yaml"), """
            # yaml-language-server: $schema=https://aka.ms/winget-manifest.installer.1.28.0.schema.json
            PackageIdentifier: Example.Multi
            PackageVersion: 2.0
            InstallerType: nullsoft
            Scope: machine
            Installers:
            - Architecture: x64
              InstallerUrl: https://example.invalid/multi-x64.exe
              InstallerSha256: AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
            ManifestType: installer
            ManifestVersion: 1.28.0
            """, new UTF8Encoding(false));

        File.WriteAllText(Path.Combine(directory, "Example.Multi.locale.en-US.yaml"), """
            # yaml-language-server: $schema=https://aka.ms/winget-manifest.defaultLocale.1.28.0.schema.json
            PackageIdentifier: Example.Multi
            PackageVersion: 2.0
            PackageLocale: en-US
            Publisher: Example Corp
            PackageName: Example Multi
            License: MIT
            ShortDescription: Multi-file YAML manifest fixture.
            ManifestType: defaultLocale
            ManifestVersion: 1.28.0
            """, new UTF8Encoding(false));

        File.WriteAllText(Path.Combine(directory, "Example.Multi.locale.fr-FR.yaml"), $"""
            # yaml-language-server: $schema=https://aka.ms/winget-manifest.locale.1.28.0.schema.json
            PackageIdentifier: Example.Multi
            PackageVersion: {localeVersion}
            PackageLocale: fr-FR
            ShortDescription: Manifeste YAML multi-fichiers.
            ManifestType: locale
            ManifestVersion: 1.28.0
            """, new UTF8Encoding(false));
    }

    private static async Task<JsonDocument> InvokeCliAsync(string cli, string[] arguments, string stdinText, int expectedExit)
    {
        var start = new ProcessStartInfo("dotnet")
        {
            UseShellExecute = false,
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardInputEncoding = new UTF8Encoding(false),
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8,
        };
        start.ArgumentList.Add(cli);
        foreach (string arg in arguments)
            start.ArgumentList.Add(arg);

        using Process process = Process.Start(start)!;
        Task<string> stdoutTask = process.StandardOutput.ReadToEndAsync();
        Task<string> stderrTask = process.StandardError.ReadToEndAsync();
        if (stdinText.Length > 0)
            await process.StandardInput.WriteAsync(stdinText);
        process.StandardInput.Close();
        await process.WaitForExitAsync();

        string output = await stdoutTask;
        string errors = await stderrTask;
        Require(process.ExitCode == expectedExit && errors.Length == 0,
            $"{string.Join(' ', arguments)}: expected exit {expectedExit}, got {process.ExitCode}.\nstdout: {output}\nstderr: {errors}");
        return JsonDocument.Parse(output);
    }

    private static void AssertScalar(YamlParseResult parsed, string pointer, string expected)
    {
        JsonElement? json = parsed.ToJsonElement(out _, out var convDiags);
        Require(convDiags.Count == 0 && json.HasValue, $"JSON conversion failed for {pointer}");
        string key = pointer.TrimStart('/');
        string? actual = json!.Value.GetProperty(key).GetString();
        Require(actual == expected, $"{pointer}: expected '{expected}', got '{actual}'");
    }

    private static void Require(bool condition, string message)
    {
        if (!condition)
            throw new InvalidOperationException(message);
    }
}
