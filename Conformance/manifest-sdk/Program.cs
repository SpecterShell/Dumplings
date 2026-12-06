using System.Diagnostics;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using Dumplings.ManifestSdk;

if (args is not [string cli, string root])
    throw new ArgumentException("Expected the built CLI DLL and the Conformance/manifest-sdk directory.");

string[] command = ["validate-document-set"];
string valid = File.ReadAllText(Path.Combine(root, "fixtures", "valid.v1.json"));
string invalid = File.ReadAllText(Path.Combine(root, "fixtures", "invalid.v1.json"));
const string ValidResponse = """{"contractVersion":1,"status":"valid","diagnostics":[]}""";
const string InvalidResponse = """
    {"contractVersion":1,"status":"invalid_document_set","diagnostics":[
      {"code":"duplicate_manifest_type","path":"/documents/1/ManifestType","relatedPath":"/documents/0/ManifestType"},
      {"code":"duplicate_locale","path":"/documents/3/PackageLocale","relatedPath":"/documents/2/PackageLocale"},
      {"code":"missing_manifest_type","path":"/documents","documentType":"defaultLocale"},
      {"code":"inconsistent_identity","path":"/documents/0/PackageIdentifier","relatedPath":"/documents/4/PackageIdentifier"},
      {"code":"inconsistent_identity","path":"/documents/0/PackageVersion","relatedPath":"/documents/4/PackageVersion"},
      {"code":"inconsistent_identity","path":"/documents/0/ManifestVersion","relatedPath":"/documents/4/ManifestVersion"}
    ]}
    """;
int passed = 0;

await Check("complete set", Bytes(valid), 0, ValidResponse);
string firstInvalid = await Check("inconsistent set", Bytes(invalid), 1, InvalidResponse);
string nextInvalid = await Check("repeated response", Bytes(invalid), 1, InvalidResponse);
if (firstInvalid != nextInvalid)
    throw new Exception("Repeated calls returned different bytes.");

using (JsonDocument request = JsonDocument.Parse(invalid))
{
    JsonElement documents = request.RootElement.GetProperty("documents");
    string before = documents.GetRawText();
    var diagnostics = DocumentSet.Validate(documents);
    if (!diagnostics.SequenceEqual(DocumentSet.Validate(documents)) || documents.GetRawText() != before)
        throw new Exception("The library changed its input or returned unstable diagnostics.");
    JsonNode? expected = JsonNode.Parse(InvalidResponse)!["diagnostics"];
    JsonNode? actual = JsonSerializer.SerializeToNode(diagnostics, new JsonSerializerOptions(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingNull,
    });
    if (!JsonNode.DeepEquals(expected, actual))
        throw new Exception("The reusable library disagrees with the CLI.");
    passed++;
}

string existingFixture = File.ReadAllText(Path.Combine(root, "..", "task-state", "explicit-state.v1.json"));
JsonObject singleton = JsonNode.Parse(existingFixture)!["referenceManifest"]!.AsObject();
await Check("existing singleton fixture", Bytes(Envelope(singleton.ToJsonString())), 0, ValidResponse);
await Check("singleton mixed into a set", Mutate(docs => docs.Add(singleton.DeepClone())), 1,
    InvalidSet("""{"code":"singleton_in_document_set","path":"/documents/4/ManifestType"}"""));
await Check("ordinal DefaultLocale mismatch", Mutate(docs => docs[3]!["DefaultLocale"] = "en-us"), 1,
    InvalidSet("""{"code":"inconsistent_default_locale","path":"/documents/1/PackageLocale","relatedPath":"/documents/3/DefaultLocale"}"""));
await Check("locale equals default locale", Mutate(docs => docs[2]!["PackageLocale"] = "en-US"), 1,
    InvalidSet("""{"code":"duplicate_locale","path":"/documents/2/PackageLocale","relatedPath":"/documents/1/PackageLocale"}"""));
await Check("locale case differences are distinct", Mutate(docs => docs[2]!["PackageLocale"] = "en-us"), 0, ValidResponse);
await Check("reordered set", Mutate(docs =>
{
    JsonNode version = docs[3]!;
    docs.RemoveAt(3);
    docs.Insert(0, version);
}), 0, ValidResponse);
await Check("unrelated payload is out of scope", Mutate(docs =>
{
    docs[0]!["Installers"] = false;
    docs[0]!["UnknownField"] = "ignored";
}), 0, ValidResponse);
await Check("UTF-8 payload", Bytes(valid.Replace("Exemple", "\u00c9chantillon", StringComparison.Ordinal)), 0, ValidResponse);
await Check("non-object, malformed fields and unsupported type", Mutate(docs =>
{
    docs[0] = null;
    docs[1]!.AsObject().Remove("PackageLocale");
    docs[2]!["ManifestType"] = "Locale";
    docs[2]!["PackageVersion"] = 1;
    docs[3]!["DefaultLocale"] = "  ";
}), 1, InvalidSet("""
    {"code":"invalid_document","path":"/documents/0"},
    {"code":"missing_field","path":"/documents/1/PackageLocale"},
    {"code":"unsupported_manifest_type","path":"/documents/2/ManifestType"},
    {"code":"invalid_field","path":"/documents/2/PackageVersion"},
    {"code":"invalid_field","path":"/documents/3/DefaultLocale"},
    {"code":"missing_manifest_type","path":"/documents","documentType":"installer"}
    """));
await Check("invalid escaped string in required field",
    Bytes(Envelope(singleton.ToJsonString().Replace("Example.Conformance", """\uD800""", StringComparison.Ordinal))), 1,
    InvalidSet("""{"code":"invalid_field","path":"/documents/0/PackageIdentifier"}"""));

const int byteLimit = 1024 * 1024;
var exactBytes = new byte[byteLimit];
Array.Fill(exactBytes, (byte)' ');
Bytes(valid).CopyTo(exactBytes, 0);
await Check("byte limit is inclusive", exactBytes, 0, ValidResponse);
string nestedValue = new string('[', 29) + "0" + new string(']', 29);
await Check("depth limit is inclusive", Bytes(valid.Replace("\"InstallerType\"", $"\"Nested\":{nestedValue},\"InstallerType\"",
    StringComparison.Ordinal)), 0, ValidResponse);
await Check("document limit is inclusive", Mutate(docs =>
{
    for (int i = docs.Count; i < 128; i++)
    {
        var locale = docs[2]!.DeepClone();
        locale["PackageLocale"] = $"fr-x-{i}";
        docs.Add(locale);
    }
}), 0, ValidResponse);

foreach (var (name, payload, code, path) in new (string, byte[], string, string)[]
{
    ("size overflow", [..exactBytes, (byte)' '], "input_too_large", ""),
    ("empty stdin", [], "invalid_json", ""),
    ("truncated JSON", Bytes("{"), "invalid_json", ""),
    ("extra JSON value", Bytes(valid + "{}"), "invalid_json", ""),
    ("invalid UTF-8", [.. Bytes("\""), 0xff, .. Bytes("\"")], "invalid_json", ""),
    ("UTF-8 BOM", [0xef, 0xbb, 0xbf, .. Bytes(valid)], "invalid_json", ""),
    ("depth overflow", Bytes(Envelope(new string('[', 31) + "0" + new string(']', 31))), "invalid_json", ""),
    ("duplicate envelope key", Bytes("""{"contractVersion":1,"contractVersion":1,"documents":[{}]}"""), "invalid_json", ""),
    ("duplicate escaped manifest key", Bytes(Envelope("""{"ManifestType":"locale","ManifestTyp\u0065":"version"}""")), "invalid_json", ""),
    ("unpaired surrogate in a property name", Bytes(Envelope("""{"\uD800":0}""")), "invalid_json", ""),
    ("non-object request", Bytes("null"), "invalid_request", ""),
    ("unknown envelope member", Bytes("""{"contractVersion":1,"documents":[{}],"extra":0}"""), "invalid_request", ""),
    ("unknown version", Bytes("""{"contractVersion":2,"documents":[{}]}"""), "unsupported_contract_version", "/contractVersion"),
    ("string version", Bytes("""{"contractVersion":"1","documents":[{}]}"""), "unsupported_contract_version", "/contractVersion"),
    ("fractional version notation", Bytes("""{"contractVersion":1.0,"documents":[{}]}"""), "unsupported_contract_version", "/contractVersion"),
    ("missing document array", Bytes("""{"contractVersion":1}"""), "invalid_request", "/documents"),
    ("empty document array", Bytes(Envelope("")), "document_count_out_of_range", "/documents"),
    ("document count overflow", Bytes(Envelope(string.Join(",", Enumerable.Repeat("null", 129)))), "document_count_out_of_range", "/documents"),
})
    await Check(name, payload, 2, InvalidRequest(code, path));

await Check("unsupported command", [], 2, InvalidRequest("invalid_command", ""), ["validate"]);
Console.WriteLine($"Passed {passed} manifest SDK conformance checks.");

byte[] Mutate(Action<JsonArray> action)
{
    JsonNode request = JsonNode.Parse(valid)!;
    action(request["documents"]!.AsArray());
    return Bytes(request.ToJsonString());
}

static byte[] Bytes(string text) => Encoding.UTF8.GetBytes(text);
static string Envelope(string documents) => $$"""{"contractVersion":1,"documents":[{{documents}}]}""";
static string InvalidSet(string issues) => $$"""{"contractVersion":1,"status":"invalid_document_set","diagnostics":[{{issues}}]}""";
static string InvalidRequest(string code, string path) => $$"""
    {"contractVersion":1,"status":"invalid_request","diagnostics":[{"code":"{{code}}","path":"{{path}}"}]}
    """;

async Task<string> Check(string name, byte[] stdin, int exitCode, string expected, string[]? arguments = null)
{
    ProcessStartInfo startInfo = new(Environment.GetEnvironmentVariable("DOTNET_HOST_PATH") ?? "dotnet")
    {
        UseShellExecute = false,
        RedirectStandardInput = true,
        RedirectStandardOutput = true,
        RedirectStandardError = true,
        StandardInputEncoding = new UTF8Encoding(false),
        StandardOutputEncoding = new UTF8Encoding(false, true),
    };
    startInfo.ArgumentList.Add(cli);
    foreach (string argument in arguments ?? command)
        startInfo.ArgumentList.Add(argument);

    using Process process = Process.Start(startInfo) ?? throw new Exception("Could not start the CLI.");
    using CancellationTokenSource timeout = new(TimeSpan.FromSeconds(20));
    Task<string> stdout = process.StandardOutput.ReadToEndAsync(timeout.Token);
    Task<string> stderr = process.StandardError.ReadToEndAsync(timeout.Token);
    try
    {
        await process.StandardInput.BaseStream.WriteAsync(stdin, timeout.Token);
        process.StandardInput.Close();
        await process.WaitForExitAsync(timeout.Token);
        if (process.ExitCode != exitCode || await stderr != "")
            throw new Exception($"{name}: expected exit {exitCode}, got {process.ExitCode}.\n{await stdout}\n{await stderr}");

        string response = await stdout;
        if (!response.EndsWith('\n') || response[..^1].Contains('\n') ||
            !JsonNode.DeepEquals(JsonNode.Parse(response), JsonNode.Parse(expected)))
            throw new Exception($"{name}: expected {expected}, got {response}");
        passed++;
        return response;
    }
    finally
    {
        if (!process.HasExited)
            process.Kill();
    }
}
