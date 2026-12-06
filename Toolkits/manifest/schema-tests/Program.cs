// SPDX-License-Identifier: MIT
using System.Text.Json;
using System.Text.Json.Nodes;
using Dumplings.ManifestSdk;
using static Dumplings.ManifestSdk.JsonSchemaIssueKind;

if (args.Length is < 1 or > 2)
    throw new ArgumentException("Expected the canonical WinGet.Manifest schema directory and optionally a PowerShell oracle JSON file.");

var files = Directory.EnumerateFiles(args[0], "*.json", SearchOption.AllDirectories).Order(StringComparer.Ordinal).ToArray();
var catalog = new WinGetSchemaCatalog(files.Select(file => Read(File.ReadAllText(file))));
const string preview = "https://aka.ms/winget-manifest.0.1.0.schema.json";
const string local = "urn:dumplings:test";
int checks = 0;

string[] roleNames = ["version", "installer", "defaultLocale", "locale", "singleton"];
string[] revisions = ["1.0.0", "1.1.0", "1.2.0", "1.4.0", "1.5.0", "1.6.0", "1.7.0", "1.9.0", "1.10.0", "1.12.0", "1.28.0"];
Require(files.Length == 1 + roleNames.Length * revisions.Length, "Unexpected canonical schema inventory");
foreach (string revision in revisions)
    foreach (string role in roleNames)
    {
        string id = Id(role, revision);
        Require(catalog.ResolveSchemaId(role, revision) == id, $"Wrong exact selection: {role}/{revision}");
        var document = Document(role, revision);
        string original = document.ToJsonString();
        Valid(catalog.Registry.Validate(id, Read(original), JsonSchemaPropertyPolicy.WinGet), id);
        document.Remove("PackageIdentifier");
        Issue(catalog.Registry.Validate(id, Read(document.ToJsonString()), JsonSchemaPropertyPolicy.WinGet),
            Instance, "required", "MissingProperty", "/PackageIdentifier", "/required", id);
    }

JsonObject legacy = new()
{
    ["Id"] = "Example.Schema", ["Version"] = "01.042", ["Name"] = "Schema fixture", ["Publisher"] = "Example", ["License"] = "MIT",
    ["Installers"] = new JsonArray(new JsonObject
    {
        ["Arch"] = "x64", ["Url"] = "https://example.invalid/content.exe", ["Sha256"] = new string('A', 64), ["InstallerType"] = "Exe",
    }),
};
Valid(catalog.Registry.Validate(preview, Read(legacy.ToJsonString()), JsonSchemaPropertyPolicy.WinGet), "preview manifest");
legacy.Remove("Id");
Issue(catalog.Registry.Validate(preview, Read(legacy.ToJsonString())), Instance, "required", "MissingProperty", "/Id", "/required", preview);
Console.WriteLine($"Canonical schemas: {files.Length} valid and {files.Length} invalid fixtures across {revisions.Length} modern revisions and preview.");

foreach (var (role, version, expected) in new (string, string, string?)[]
{
    ("installer", "1.3.5", Id("installer", "1.2.0")),
    ("singleton", "1.8", Id("singleton", "1.7.0")),
    ("locale", "1.9.999", Id("locale", "1.9.0")),
    ("locale", "1.10", Id("locale", "1.10.0")),
    ("defaultLocale", "1.11.9", Id("defaultLocale", "1.10.0")),
    ("locale", "1.24.0", Id("locale", "1.12.0")),
    ("version", "1.28.7", Id("version", "1.28.0")),
    ("version", "1.98.0", Id("version", "1.28.0")),
    ("preview", "0.6.0", preview),
    ("installer", "0.1.0", null),
    ("preview", "1.0.0", null),
    ("singleton", "2.0.0", null),
    ("singleton", "1.28.0-preview", null),
    ("installer", "1.28.0.1", null),
})
{
    Require(catalog.ResolveSchemaId(role, version) == expected, $"Wrong nearest selection: {role}/{version}");
    checks++;
}
var partial = new WinGetSchemaCatalog([
    Read($$"""{"$id":"{{Id("version", "1.28.0")}}"}"""), Read($$"""{"$id":"{{Id("installer", "1.12.0")}}"}"""),
]);
Require(partial.ResolveSchemaId("installer", "1.28.0") is null, "Missing role fell back to a different revision");
checks++;
Console.WriteLine("Selection: exact lookup for all 56 plus 15 independent nearest, preview, invalid-version, and incomplete-catalog checks.");

string installerId = Id("installer", "1.28.0");
var current = Document("installer", "1.28.0");
current["ReleaseDate"] = "2024-02-29";
current["InstallerSuccessCodes"] = new JsonArray(4294967295L, -2147483648L);
current["Markets"] = new JsonObject { ["AllowedMarkets"] = new JsonArray("US") };
Valid(catalog.Registry.Validate(installerId, Read(current.ToJsonString())), "official bounds, date and oneOf");
current["Markets"]!["AllowedMarkets"]![0] = "US\n";
Issue(catalog.Registry.Validate(installerId, Read(current.ToJsonString())),
    Instance, "oneOf", "MatchCount", "/Markets", "/definitions/Markets/oneOf", installerId);
current["Markets"]!["AllowedMarkets"]![0] = "US";
current["ReleaseDate"] = "2025-02-29";
current["InstallerSuccessCodes"] = new JsonArray(0, 4294967296L);
current["Markets"]!["ExcludedMarkets"] = new JsonArray("CA");
current["Installers"]![0]!["InstallerSha256"] = new string('X', 64);
var official = catalog.Registry.Validate(installerId, Read(current.ToJsonString()));
Issue(official, Instance, "format", "InvalidDate", "/ReleaseDate", "/definitions/ReleaseDate/format", installerId);
Issue(official, Instance, "not", "ProhibitedMatch", "/InstallerSuccessCodes/0", "/definitions/InstallerReturnCode/not", installerId);
Issue(official, Instance, "maximum", "AboveMaximum", "/InstallerSuccessCodes/1", "/definitions/InstallerReturnCode/maximum", installerId);
Issue(official, Instance, "oneOf", "MatchCount", "/Markets", "/definitions/Markets/oneOf", installerId);
Issue(official, Instance, "pattern", "PatternMismatch", "/Installers/0/InstallerSha256", "/definitions/Installer/properties/InstallerSha256/pattern", installerId);

foreach (var (schema, data) in new (string, string)[]
{
    ("""{"type":["null","integer"]}""", "null"),
    ("""{"type":"integer","format":"long"}""", "-9223372036854775808.0"),
    ("""{"type":"number","minimum":1e4000,"maximum":1.001e4000}""", "1.0001e4000"),
    ("""{"enum":[{"x":[1e1000000,0,false]}]}""", """{"x":[10e999999,-0e-1000000,false]}"""),
    ("""{"oneOf":[{"enum":[0]},{"const":false}]}""", "false"),
    ("""{"not":{"enum":[0]}}""", "false"),
    ("""{"pattern":"^\\$$"}""", "\"$\""),
    ("""{"pattern":"^USD\\$"}""", "\"USD$ suffix\""),
    ("""{"type":"string","minLength":1,"maxLength":1}""", "\"\\uD83D\\uDE00\""),
    ("""{"type":"array","uniqueItems":true}""", """[0,false,[1,2],[2,1],{},[]]"""),
    ("""{"properties":{"known":{"default":7}}}""", """{"unknown":1}"""),
    ("""{"properties":{"next":{"$ref":"#"}},"type":"object"}""", """{"next":{"next":{}}}"""),
    ("""{"definitions":{"x":{"type":"integer"}},"$ref":"#/definitions/x","type":"string"}""", "1"),
    ("""{"definitions":{"%FF":true},"$ref":"#/definitions/%25FF"}""", "null"),
    ("""{"definitions":{"caf\u00E9~1":true},"$ref":"#/definitions/caf%C3%A9~01"}""", "null"),
})
    Valid(Run(schema, data), schema);

foreach (var (schema, data, kind, keyword, reason, path, schemaPath) in new (string, string, JsonSchemaIssueKind, string, string, string, string)[]
{
    ("false", "0", Instance, "", "FalseSchema", "", ""),
    ("""{"const":false}""", "0", Instance, "const", "NotEqual", "", "/const"),
    ("""{"enum":["x",true]}""", "null", Instance, "enum", "NotAllowed", "", "/enum"),
    ("""{"not":{"enum":[0]}}""", "-0.0e15", Instance, "not", "ProhibitedMatch", "", "/not"),
    ("""{"oneOf":[{"type":"integer"},{"const":1}]}""", "1.00", Instance, "oneOf", "MatchCount", "", "/oneOf"),
    ("""{"enum":[1]}""", "1e2147483648", Limit, "", "NumberLimitExceeded", "", ""),
    ("""{"const":[{"n":1e2147483648}]}""", """[{"n":1}]""", Limit, "", "NumberLimitExceeded", "", "/const/0/n"),
    ("""{"enum":[{"x":[1]}]}""", """{"x":[1e-2147483649]}""", Limit, "", "NumberLimitExceeded", "/x/0", ""),
    ("""{"type":"integer"}""", "1e-4000", Instance, "type", "TypeMismatch", "", "/type"),
    ("""{"type":"integer","format":"long"}""", "9223372036854775808", Instance, "format", "InvalidLong", "", "/format"),
    ("""{"minimum":-1.0001}""", "-1.00010000000000000000000000000000001", Instance, "minimum", "BelowMinimum", "", "/minimum"),
    ("""{"type":"integer"}""", "1e1000001", Limit, "", "NumberLimitExceeded", "", ""),
    ("""{"minItems":2}""", "[]", Instance, "minItems", "TooFewItems", "", "/minItems"),
    ("""{"maxItems":1}""", "[0,1]", Instance, "maxItems", "TooManyItems", "", "/maxItems"),
    ("""{"uniqueItems":true}""", """[{"a":0,"b":null},{"b":null,"a":0.0}]""", Instance, "uniqueItems", "DuplicateItem", "/1", "/uniqueItems"),
    ("""{"uniqueItems":true}""", "[100,1e2]", Instance, "uniqueItems", "DuplicateItem", "/1", "/uniqueItems"),
    ("""{"pattern":"^[A-Z]+$"}""", "\"lower\"", Instance, "pattern", "PatternMismatch", "", "/pattern"),
    ("""{"pattern":"^\\w+$"}""", "\"\u00E9\"", Instance, "pattern", "PatternMismatch", "", "/pattern"),
    ("""{"minLength":2}""", "\"a\"", Instance, "minLength", "TooShort", "", "/minLength"),
    ("""{"maxLength":1}""", "\"ab\"", Instance, "maxLength", "TooLong", "", "/maxLength"),
    ("""{"properties":{"a/b~c":{"type":"number"}}}""", """{"a/b~c":true}""", Instance, "type", "TypeMismatch", "/a~1b~0c", "/properties/a~1b~0c/type"),
    ("""{"additionalProperties":false}""", """{"extra":1}""", Instance, "additionalProperties", "UnknownProperty", "/extra", "/additionalProperties"),
    ("""{"additionalProperties":{"type":"integer"}}""", """{"Extra":false}""", Instance, "type", "TypeMismatch", "/Extra", "/additionalProperties/type"),
    ("""{"definitions":{"a/b~c":{"type":"integer"}},"$ref":"#/definitions/a~1b~0c"}""", "false", Instance, "type", "TypeMismatch", "", "/definitions/a~1b~0c/type"),
    ("""{"definitions":{"A":{"oneOf":[{"type":"null"},{"type":"integer"}]}},"$ref":"#%2Fdefinitions%2FA%2FoneOf%2F1"}""", "false", Instance, "type", "TypeMismatch", "", "/definitions/A/oneOf/1/type"),
    ("""{"$ref":"#/Bad~2Key"}""", "null", Schema, "$ref", "InvalidPointer", "", "/$ref"),
    ("""{"$ref":"#%zz"}""", "null", Schema, "$ref", "InvalidPointer", "", "/$ref"),
    ("""{"definitions":{"%FF":true},"$ref":"#/definitions/%FF"}""", "null", Schema, "$ref", "InvalidPointer", "", "/$ref"),
    ("""{"definitions":{"%E2":true},"$ref":"#/definitions/%E2"}""", "null", Schema, "$ref", "InvalidPointer", "", "/$ref"),
    ("""{"$ref":"#/missing"}""", "null", Schema, "$ref", "PointerNotFound", "", "/$ref"),
    ("""{"$ref":"https://example.invalid/remote.json"}""", "null", Schema, "$ref", "SchemaNotRegistered", "", "/$ref"),
    ("""{"$ref":"file:///missing-on-purpose.json"}""", "null", Schema, "$ref", "SchemaNotRegistered", "", "/$ref"),
    ("""{"$ref":"#"}""", "null", Schema, "$ref", "ReferenceCycle", "", "/$ref"),
    ("""{"not":{"oneOf":[false,{"$ref":"#"}]}}""", "null", Schema, "$ref", "ReferenceCycle", "", "/not/oneOf/1/$ref"),
    ("""{"not":{"oneOf":[{"if":true},false]}}""", "null", Schema, "if", "UnsupportedKeyword", "", "/not/oneOf/0/if"),
    ("""{"definitions":{"unused":{"patternProperties":{}}}}""", "null", Schema, "patternProperties", "UnsupportedKeyword", "", "/definitions/unused/patternProperties"),
    ("""{"format":"email"}""", "null", Schema, "format", "UnsupportedFormat", "", "/format"),
    ("""{"$schema":"https://json-schema.org/draft/2020-12/schema"}""", "null", Schema, "$schema", "UnsupportedDialect", "", "/$schema"),
    ("""{"properties":{"child":{"$id":"nested"}}}""", "null", Schema, "$id", "UnsupportedNestedId", "", "/properties/child/$id"),
    ("""{"pattern":"["}""", "null", Schema, "pattern", "InvalidPattern", "", "/pattern"),
    ("""{"items":[true]}""", "null", Schema, "", "InvalidSchemaShape", "", "/items"),
    ("""{"minLength":"2"}""", "null", Schema, "minLength", "InvalidKeywordValue", "", "/minLength"),
    ("{}", """{"text":"\uD800"}""", Instance, "", "InvalidString", "/text", ""),
})
    Issue(Run(schema, data), kind, keyword, reason, path, schemaPath, local);

var casing = Run("""{"required":["Name"],"properties":{"Name":{"type":"string"}}}""", """{"name":1,"Other":true}""", JsonSchemaPropertyPolicy.WinGet);
Issue(casing, Instance, "properties", "PropertyNameCase", "/name", "/properties", local);
Issue(casing, Instance, "type", "TypeMismatch", "/name", "/properties/Name/type", local);
Issue(casing, Instance, "properties", "UnknownProperty", "/Other", "/properties", local);
Require(casing.Diagnostics.Count == 3 && casing.Diagnostics[0].ExpectedName == "Name", "WinGet casing policy");

const string rootId = "https://example.invalid/schemas/root.json";
const string childId = "https://example.invalid/schemas/types.json";
var linked = new OfflineJsonSchemaRegistry(new Dictionary<string, JsonElement>
{
    [rootId] = Read("""{"properties":{"target":{"$ref":"types.json#/definitions/Target"},"network":{"$ref":"//example.invalid/schemas/types.json#/definitions/Target"},"absolutePath":{"$ref":"/schemas/types.json#/definitions/Target"},"cycle":{"$ref":"types.json#/definitions/Cycle"}}}"""),
    [childId] = Read("""{"definitions":{"Target":{"$ref":"#/definitions/Inner"},"Inner":{"type":"string"},"Cycle":{"not":{"$ref":"root.json#/properties/cycle"}}}}"""),
});
Issue(linked.Validate(rootId, Read("""{"target":4}""")), Instance, "type", "TypeMismatch", "/target", "/definitions/Inner/type", childId);
Valid(linked.Validate(rootId, Read("""{"network":"valid","absolutePath":"valid"}""")), "network and root-relative paths resolve offline");
Issue(linked.Validate(rootId, Read("""{"network":4}""")), Instance, "type", "TypeMismatch", "/network", "/definitions/Inner/type", childId);
Issue(linked.Validate(rootId, Read("""{"cycle":4}""")), Schema, "$ref", "ReferenceCycle", "/cycle", "/properties/cycle/$ref", rootId);

string deep = new string('[', 70) + "null" + new string(']', 70);
Require(Run("true", deep).Diagnostics.Single().Reason == "MaximumDepth", "instance depth limit");
string extensive = "[" + string.Join(",", Enumerable.Repeat("null", 262_145)) + "]";
Issue(Run("true", extensive), Limit, "", "MaximumWork", "/262142", "", local);
string repeated = "[" + string.Join(",", Enumerable.Repeat("true", 256)) + "]";
var limited = Run("""{"uniqueItems":true}""", repeated);
Require(limited.Diagnostics.Count == 128 && limited.Diagnostics[^1].Reason == "MaximumDiagnostics", "diagnostic cap");
string large = JsonSerializer.Serialize(Enumerable.Range(0, 2048).Select(i => i.ToString()).ToArray());
Valid(Run("""{"maxItems":2048,"uniqueItems":true}""", large), "official-size unique array");

var parallelInput = Read(Document("version", "1.28.0").ToJsonString());
Parallel.For(0, 8, _ => Require(catalog.Registry.Validate(Id("version", "1.28.0"), parallelInput).IsValid, "registry concurrency"));
checks += 4;
Console.WriteLine($"{checks} offline schema checks passed.");

if (args.Length == 2)
{
    var samples = Read(File.ReadAllText(args[1])).GetProperty("cases");
    Require(samples.GetArrayLength() == 14, "Missing PowerShell schema observations");
    foreach (var row in samples.EnumerateArray())
    {
        var result = catalog.Registry.Validate(row.GetProperty("schemaId").GetString()!, row.GetProperty("document"), JsonSchemaPropertyPolicy.WinGet);
        var expected = row.GetProperty("diagnostics").EnumerateArray().Select(diagnostic =>
            (diagnostic.GetProperty("Keyword").GetString(), diagnostic.GetProperty("Reason").GetString(), diagnostic.GetProperty("Field").GetString() ?? ""))
            .OrderBy(value => value.Item1, StringComparer.Ordinal).ThenBy(value => value.Item2, StringComparer.Ordinal).ThenBy(value => value.Item3, StringComparer.Ordinal);
        var actual = result.Diagnostics.Select(diagnostic => ((string?)diagnostic.Keyword, (string?)diagnostic.Reason, diagnostic.PropertyName ?? ""))
            .OrderBy(value => value.Item1, StringComparer.Ordinal).ThenBy(value => value.Item2, StringComparer.Ordinal).ThenBy(value => value.Item3, StringComparer.Ordinal);
        Require(result.Diagnostics.All(issue => issue.Kind == Instance) && expected.SequenceEqual(actual),
            $"PowerShell diagnostic mismatch: {row.GetProperty("name")}\nExpected: {row.GetProperty("diagnostics")}\nActual: {JsonSerializer.Serialize(result.Diagnostics)}");
    }
    Console.WriteLine($"{samples.GetArrayLength()} PowerShell schema cases matched.");
}

JsonSchemaValidationResult Run(string schema, string data, JsonSchemaPropertyPolicy policy = JsonSchemaPropertyPolicy.Schema) =>
    new OfflineJsonSchemaRegistry(new Dictionary<string, JsonElement> { [local] = Read(schema) }).Validate(local, Read(data), policy);

static string Id(string role, string revision) => $"https://aka.ms/winget-manifest.{role.ToLowerInvariant()}.{revision}.schema.json";

static JsonObject Document(string role, string revision)
{
    JsonObject document = new()
    {
        ["PackageIdentifier"] = "Example.Schema", ["PackageVersion"] = "01.042", ["ManifestType"] = role, ["ManifestVersion"] = revision,
    };
    if (role == "version") document["DefaultLocale"] = "en-US";
    if (role is "defaultLocale" or "locale" or "singleton") document["PackageLocale"] = "en-US";
    if (role is "defaultLocale" or "singleton")
    {
        document["PackageName"] = "Schema fixture";
        document["Publisher"] = "Example";
        document["License"] = "MIT";
        document["ShortDescription"] = "Static fixture for official schemas.";
    }
    if (role is "installer" or "singleton")
        document["Installers"] = new JsonArray(new JsonObject
        {
            ["Architecture"] = "x64", ["InstallerUrl"] = "https://example.invalid/content.exe",
            ["InstallerSha256"] = new string('A', 64), ["InstallerType"] = "nullsoft",
        });
    return document;
}

static JsonElement Read(string json)
{
    using var parsed = JsonDocument.Parse(json, new JsonDocumentOptions { MaxDepth = 128, AllowDuplicateProperties = false });
    return parsed.RootElement.Clone();
}

void Valid(JsonSchemaValidationResult result, string label)
{
    Require(result.IsValid, label + ": " + JsonSerializer.Serialize(result.Diagnostics));
    checks++;
}

void Issue(JsonSchemaValidationResult result, JsonSchemaIssueKind kind, string keyword, string reason, string path, string schemaPath, string id)
{
    Require(result.Diagnostics.Any(d => d.Kind == kind && d.Keyword == keyword && d.Reason == reason && d.InstancePath == path && d.SchemaPath == schemaPath && d.SchemaId == id),
        $"Missing {kind}: {reason}/{keyword} at {path}, schema {id}{schemaPath}: {JsonSerializer.Serialize(result.Diagnostics)}");
    checks++;
}

static void Require(bool condition, string message)
{
    if (!condition) throw new InvalidOperationException(message);
}
