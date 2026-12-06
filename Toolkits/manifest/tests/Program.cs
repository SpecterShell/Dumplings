using System.Diagnostics;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
using Dumplings.ManifestSdk;

if (args.Length is < 2 or > 3)
    throw new ArgumentException("Expected the built CLI DLL, the tests directory, and optionally a staged oracle directory.");

string cli = Path.GetFullPath(args[0]);
string fixtureDirectory = Path.Combine(args[1], "fixtures");
string? oracle = args.Length == 3 ? args[2] : null;
string manifestVersion = "1.28.0";
if (oracle is not null)
{
    using var catalogVersion = JsonDocument.Parse(File.ReadAllText(Path.Combine(oracle, "catalog.json")));
    if (catalogVersion.RootElement.TryGetProperty("manifestVersion", out var selected))
        manifestVersion = selected.GetString()!;
}
var options = new JsonSerializerOptions(JsonSerializerDefaults.Web)
{
    DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
};
int passed = 0;

string[] fixtures = ["singleton", "mixed", "model-only", "compaction-atomic"];
foreach (string name in fixtures)
{
    string request = ReadRequest(name + ".request.json");
    using var expected = ReadJson(fixtureDirectory, name + ".model.json");
    AuthoredManifest model;
    using (var parsed = JsonDocument.Parse(request))
    {
        var documents = parsed.RootElement.GetProperty("documents");
        var before = documents.GetRawText();
        var result = AuthoredManifest.Project(documents);
        Require(result.Diagnostics.Count == 0 && result.Model is not null, name + ": unexpected model diagnostics");
        model = result.Model!;
        Parallel.For(0, 8, _ =>
        {
            var again = AuthoredManifest.Project(documents);
            Equal(expected.RootElement, JsonSerializer.SerializeToElement(again.Model, options), name + ": concurrent projection");
        });
        Require(documents.GetRawText() == before, name + ": input changed");
    }

    // All projected values must survive disposal of the input document.
    Equal(expected.RootElement, JsonSerializer.SerializeToElement(model, options), name + ": standalone projection");
    passed++;
    using var response = await Invoke("project-authored-model", request, 0);
    Require(response.RootElement.GetProperty("status").GetString() == "valid" &&
        response.RootElement.GetProperty("diagnostics").GetArrayLength() == 0, name + ": invalid CLI result");
    Equal(expected.RootElement, response.RootElement.GetProperty("model"), name + ": CLI projection");
    passed++;

    string modelBeforeEmission = JsonSerializer.Serialize(model, options);
    JsonElement emitted = AuthoredDocumentWriter.Write(model);
    Require(modelBeforeEmission == JsonSerializer.Serialize(model, options), name + ": emission changed its source model");
    Require(emitted.GetRawText() == AuthoredDocumentWriter.Write(model).GetRawText(), name + ": emission not deterministic");
    AuthoredManifest reread = AuthoredManifest.Project(emitted).Model ?? throw new Exception(name + ": cannot reread emission");
    Require(reread.SourceFormat == "MultiFile", name + ": emitted source format was not multi-file");
    EqualEffective(expected.RootElement, JsonSerializer.SerializeToElement(reread, options), name + ": model round trip");
    Equal(emitted, AuthoredDocumentWriter.Write(reread), name + ": second compaction");
    Equal(emitted, AuthoredDocumentWriter.Write(model with { InstallerDefaults = JsonSerializer.SerializeToElement(new { InstallerType = "outdated" }) }),
        name + ": stale defaults affected output");
    passed++;

    using var compactResponse = await Invoke("compact-authored-document-set", request, 0);
    Require(compactResponse.RootElement.GetProperty("status").GetString() == "valid", name + ": invalid CLI emission");
    Equal(emitted, compactResponse.RootElement.GetProperty("documents"), name + ": CLI compaction");
    passed++;

    if (name == "singleton")
    {
        using var golden = ReadJson(fixtureDirectory, name + ".emitted.json");
        Equal(golden.RootElement, emitted, "singleton emission matches the production writer golden");
        passed++;
    }
    else if (name == "compaction-atomic")
    {
        JsonElement installer = GetRole(emitted, "installer");
        Require(!installer.TryGetProperty("Dependencies", out _) && installer.GetProperty("Scope").GetString() == "machine",
            "Only safe common fields may move to the root");
        foreach (var entry in installer.GetProperty("Installers").EnumerateArray())
        {
            Require(entry.GetProperty("Dependencies").GetProperty("WindowsFeatures")[0].GetString() == "NetFx3",
                "Partially common dependencies were split");
            Require(!entry.GetProperty("InstallerSwitches").TryGetProperty("Silent", out _), "Common switch leaf was not compacted");
        }
        Require(!GetRole(emitted, "locale").TryGetProperty("Publisher", out _), "Additional locale was materialized from its default");
        passed++;
    }

    if (oracle is not null)
    {
        using var actual = ReadJson(oracle, name + ".model.json");
        Equal(actual.RootElement, response.RootElement.GetProperty("model"), name + ": staged PowerShell projection");
        passed++;
        if (File.Exists(Path.Combine(oracle, name + ".sdk-reread.model.json")))
        {
            using var stagedReread = ReadJson(oracle, name + ".sdk-reread.model.json");
            EqualEffective(actual.RootElement, stagedReread.RootElement, name + ": stage reread of SDK output");
            using var stagedCompact = ReadJson(oracle, name + ".ps-compact.json");
            if (name == "compaction-atomic")
            {
                using var stagedOwnReread = ReadJson(oracle, name + ".ps-reread.model.json");
                EqualEffective(actual.RootElement, stagedOwnReread.RootElement, name + ": stage reread of its own output");
            }
            JsonElement installer = GetRole(emitted, "installer");
            Equal(stagedCompact.RootElement.GetProperty("installers"), installer.GetProperty("Installers"), name + ": stage installer override parity");
            var defaults = installer.EnumerateObject().Where(property => property.Name is not
                ("PackageIdentifier" or "PackageVersion" or "ManifestType" or "ManifestVersion" or "Channel" or "Installers"))
                .ToDictionary(property => property.Name, property => property.Value, StringComparer.Ordinal);
            Equal(stagedCompact.RootElement.GetProperty("defaults"), JsonSerializer.SerializeToElement(defaults), name + ": stage root compaction parity");
            passed++;
        }
    }
}

var raw = JsonNode.Parse(ReadRequest("mixed.request.json"))!;
var rawDocs = raw["documents"]!.AsArray();
var version = rawDocs.Single(document => document!["ManifestType"]!.GetValue<string>() == "version")!;
var rawInstaller = rawDocs.Single(document => document!["ManifestType"]!.GetValue<string>() == "installer")!;
var additional = rawDocs.Single(document => document!["ManifestType"]!.GetValue<string>() == "locale")!;
var defaultLocale = rawDocs.Single(document => document!["ManifestType"]!.GetValue<string>() == "defaultLocale")!;
version["UnmodeledVersionKey"] = new JsonArray(new JsonArray(false, 0, null));
rawInstaller["UnmodeledInstallerKey"] = new JsonObject { ["Empty"] = new JsonObject() };
additional["LocaleExtension"] = new JsonArray(new JsonArray(0));
defaultLocale["Tags"] = new JsonArray("z", "a", "z");
int row = 0;
foreach (var entry in rawInstaller["Installers"]!.AsArray())
{
    entry!["PackageFamilyName"] = "Example_ExplicitEvenIfIncompatible";
    entry["NestedInstallerType"] = "msi";
    entry["Markets"] = new JsonObject();
    entry["InstallerSuccessCodes"] = row++ % 2 == 0 ? new JsonArray(4, 5) : new JsonArray(5, 4);
    entry["Authentication"] = new JsonObject
    {
        ["MicrosoftEntraIdAuthenticationInfo"] = new JsonObject { ["Resource"] = "common", ["Scope"] = "scope-" + row },
    };
}
using (var response = await Invoke("compact-authored-document-set", raw.ToJsonString(), 0))
using (var parsed = JsonDocument.Parse(raw.ToJsonString()))
{
    JsonElement emitted = response.RootElement.GetProperty("documents");
    foreach (var (role, field, authored) in new[]
    {
        ("version", "UnmodeledVersionKey", version), ("installer", "UnmodeledInstallerKey", rawInstaller),
        ("locale", "LocaleExtension", additional), ("defaultLocale", "Tags", defaultLocale),
    })
        Equal(JsonSerializer.SerializeToElement(authored[field]), GetRole(emitted, role).GetProperty(field), role + ": lost authored shape");
    JsonElement installer = GetRole(emitted, "installer");
    Require(installer.GetProperty("Installers").EnumerateArray().All(entry =>
        entry.TryGetProperty("PackageFamilyName", out _) && entry.TryGetProperty("NestedInstallerType", out _) &&
        entry.GetProperty("Markets").ValueKind == JsonValueKind.Object), "Compaction erased explicit values or empty maps");
    Require(!installer.TryGetProperty("InstallerSuccessCodes", out _) &&
        installer.GetProperty("Authentication").GetProperty("MicrosoftEntraIdAuthenticationInfo").GetProperty("Resource").GetString() == "common",
        "Compaction reordered unequal arrays or failed to promote a common nested dictionary leaf");
    var before = AuthoredManifest.Project(parsed.RootElement.GetProperty("documents")).Model!;
    var after = AuthoredManifest.Project(emitted).Model!;
    EqualEffective(JsonSerializer.SerializeToElement(before, options), JsonSerializer.SerializeToElement(after, options), "gated and unclassified extension round trip");
    passed++;
}

foreach (string request in new[]
{
    Mutate(docs => docs[0]!["UnclassifiedSingleton"] = true),
    Mutate(docs => docs[0]!["Installers"]!.AsArray().Clear()),
})
{
    using var response = await Invoke("compact-authored-document-set", request, 1);
    Require(response.RootElement.GetProperty("diagnostics")[0].GetProperty("code").GetString() == "invalid_authored_model" &&
        !response.RootElement.TryGetProperty("documents", out _), "Invalid write emitted documents");
    passed++;
}

await Invalid(docs => docs[0]!["ManifestVersion"] = "1.11.0", "unsupported_model_manifest_version", "/documents/0/ManifestVersion");
await Invalid(docs => docs[0]!.AsObject().Remove("Installers"), "missing_field", "/documents/0/Installers");
await Invalid(docs => docs[0]!["Installers"] = false, "invalid_field", "/documents/0/Installers");
await Invalid(docs => docs[0]!["Installers"]![0] = null, "invalid_field", "/documents/0/Installers/0");
await Invalid(docs => docs[0]!["Channel"] = false, "invalid_field", "/documents/0/Channel");
await Invalid(docs => docs[0]!["Localization"] = new JsonArray(new JsonObject { ["PackageLocale"] = "en-us" }), "duplicate_locale",
    "/documents/0/Localization/0/PackageLocale");
await Invalid(docs => docs[0]!["Localization"] = new JsonArray(new JsonObject()), "missing_field",
    "/documents/0/Localization/0/PackageLocale");
await Invalid(docs =>
{
    var installers = docs[0]!["Installers"]!.AsArray();
    while (installers.Count <= 1024)
        installers.Add(new JsonObject());
}, "model_projection_limit", "/documents/0/Installers");

string invalidScalar = File.ReadAllText(Path.Combine(fixtureDirectory, "model-only.request.json"))
    .Replace("preserve me", "\\uD800", StringComparison.Ordinal);
using (var response = await Invoke("project-authored-model", invalidScalar, 1))
{
    var issue = response.RootElement.GetProperty("diagnostics")[0];
    Require(issue.GetProperty("code").GetString() == "invalid_field" &&
        issue.GetProperty("path").GetString() == "/documents/0/Installers/0/ExtensionData/Literal", "Invalid escaped scalar diagnostic");
    passed++;
}

string typed = Mutate(docs => docs[0]!["Installers"]![0]!["ExtensionData"] = JsonNode.Parse("""{"Rows":[[false,0,null]]}"""));
using (var response = await Invoke("project-authored-model", typed, 0))
using (var expected = JsonDocument.Parse("""{"Rows":[[false,0,null]]}"""))
{
    Equal(expected.RootElement, response.RootElement.GetProperty("model").GetProperty("installers")[0].GetProperty("ExtensionData"),
        "unknown nested arrays and JSON scalar types");
    passed++;
}

string nested = Mutate(docs =>
{
    JsonNode document = docs[0]!;
    JsonNode installer = document["Installers"]![0]!;
    document["Authentication"] = JsonNode.Parse("""{"AuthenticationType":"microsoftEntraId","MicrosoftEntraIdAuthenticationInfo":{"Resource":"root","Scope":"root"}}""");
    installer["Authentication"] = JsonNode.Parse("""{"MicrosoftEntraIdAuthenticationInfo":{"Scope":"child"}}""");
    document["ProductCode"] = "MsiProduct";
    document["PackageFamilyName"] = "Example_Family";
    document["NestedInstallerType"] = "msi";
    installer["InstallerType"] = "zip";
    installer["NestedInstallerType"] = "msix";
});
using (var response = await Invoke("project-authored-model", nested, 0))
using (var expected = JsonDocument.Parse("""{"AuthenticationType":"microsoftEntraId","MicrosoftEntraIdAuthenticationInfo":{"Resource":"root","Scope":"child"}}"""))
{
    var entry = response.RootElement.GetProperty("model").GetProperty("installers")[0];
    Equal(expected.RootElement, entry.GetProperty("Authentication"), "recursive dictionary merge");
    Require(!entry.TryGetProperty("ProductCode", out _) && entry.GetProperty("PackageFamilyName").GetString() == "Example_Family",
        "Explicit ZIP nested type did not control root reference inheritance");
    passed++;
}
await Invalid(docs =>
{
    docs[0]!["InstallerSwitches"]!["Custom"] = new string('x', 65536);
    var installers = docs[0]!["Installers"]!.AsArray();
    while (installers.Count <= 64)
        installers.Add(new JsonObject());
}, "model_projection_limit", "/documents/0/Installers");

string historical = Mutate(docs => docs[0]!["ManifestVersion"] = "1.12.0");
using (var consistency = await Invoke("validate-document-set", historical, 0))
{
    Require(!consistency.RootElement.TryGetProperty("model", out _), "Preflight contract acquired a model");
    passed++;
}

foreach (string revision in new[] { "1.12.0", "1.28.0" })
{
    var request = JsonNode.Parse(ReadRequest("mixed.request.json"))!;
    foreach (var document in request["documents"]!.AsArray())
        document!["ManifestVersion"] = revision;
    var physicalInstaller = request["documents"]!.AsArray().Single(document => document!["ManifestType"]!.GetValue<string>() == "installer")!;
    physicalInstaller["DesiredStateConfiguration"] = new JsonObject { ["Resources"] = new JsonArray() };
    using var parsed = JsonDocument.Parse(request.ToJsonString());
    var model = AuthoredManifest.Project(parsed.RootElement.GetProperty("documents")).Model!;
    bool knownField = revision == "1.28.0";
    Require(model.InstallerDefaults.TryGetProperty("DesiredStateConfiguration", out _) == knownField,
        revision + ": version-specific field was misclassified");
    Require(model.Installers.All(entry => entry.TryGetProperty("DesiredStateConfiguration", out _) == knownField),
        revision + ": unsupported root field was inherited");
    var emitted = AuthoredDocumentWriter.Write(model);
    Equal(JsonSerializer.SerializeToElement(physicalInstaller["DesiredStateConfiguration"]),
        GetRole(emitted, "installer").GetProperty("DesiredStateConfiguration"), revision + ": root extension was lost");
    EqualEffective(JsonSerializer.SerializeToElement(model, options),
        JsonSerializer.SerializeToElement(AuthoredManifest.Project(emitted).Model, options), revision + ": field-role round trip");
    passed++;

    physicalInstaller.AsObject().Remove("DesiredStateConfiguration");
    foreach (var entry in physicalInstaller["Installers"]!.AsArray())
        entry!["DesiredStateConfiguration"] = new JsonObject { ["Resources"] = new JsonArray() };
    using var entryOnly = JsonDocument.Parse(request.ToJsonString());
    var entryModel = AuthoredManifest.Project(entryOnly.RootElement.GetProperty("documents")).Model!;
    var entryWritten = GetRole(AuthoredDocumentWriter.Write(entryModel), "installer");
    Require(entryWritten.TryGetProperty("DesiredStateConfiguration", out _) == knownField,
        revision + ": unqualified installer field was compacted to the root");
    Require(entryWritten.GetProperty("Installers").EnumerateArray().All(entry =>
        entry.TryGetProperty("DesiredStateConfiguration", out _) != knownField), revision + ": installer extension was lost");
    passed++;

    string singleton = Mutate(docs =>
    {
        docs[0]!["ManifestVersion"] = revision;
        docs[0]!["DesiredStateConfiguration"] = new JsonObject { ["Resources"] = new JsonArray() };
    });
    using var output = await Invoke("compact-authored-document-set", singleton, knownField ? 0 : 1);
    Require((output.RootElement.GetProperty("status").GetString() == "valid") == knownField,
        revision + ": unknown singleton field was assigned an invented output role");
    passed++;
}

if (oracle is not null)
{
    using var catalog = JsonDocument.Parse(File.ReadAllText(Path.Combine(oracle, "catalog.json")));
    var installer = catalog.RootElement.GetProperty("installerFields").EnumerateArray().Select(value => value.GetString()!).ToArray();
    var locale = catalog.RootElement.GetProperty("singletonLocaleFields").EnumerateArray().Select(value => value.GetString()!).ToArray();
    var fixture = new JsonObject
    {
        ["PackageIdentifier"] = "Example.Catalog", ["PackageVersion"] = "1", ["ManifestType"] = "singleton",
        ["ManifestVersion"] = manifestVersion, ["Installers"] = new JsonArray(), ["Unclassified"] = false,
    };
    foreach (string field in installer.Concat(locale))
        fixture.Add(field, null);
    fixture["PackageLocale"] = "en-US";
    using var document = JsonDocument.Parse(new JsonArray(fixture).ToJsonString());
    var model = AuthoredManifest.Project(document.RootElement).Model!;
    Require(Fields(model.InstallerDefaults).SequenceEqual(installer.Order(StringComparer.Ordinal)), "Installer catalog drift");
    Require(Fields(model.DefaultLocalization).SequenceEqual(locale.Order(StringComparer.Ordinal)), "Singleton locale catalog drift");
    passed++;

    string[] promote = catalog.RootElement.GetProperty("compactableFields").EnumerateArray().Select(value => value.GetString()!).ToArray();
    using var msixArp = JsonDocument.Parse("""[{"InstallerType":"msix"}]""");
    var authored = installer.ToDictionary(field => field, _ => JsonSerializer.SerializeToElement<object?>(null), StringComparer.Ordinal);
    authored["InstallerType"] = JsonSerializer.SerializeToElement("zip");
    authored["NestedInstallerType"] = JsonSerializer.SerializeToElement("msi");
    authored["AppsAndFeaturesEntries"] = msixArp.RootElement;
    var modeledCatalog = model with { Installers = [JsonSerializer.SerializeToElement(authored)], UnclassifiedSingletonFields = null };
    var written = GetRole(AuthoredDocumentWriter.Write(modeledCatalog), "installer");
    Require(Fields(written).Where(field => authored.ContainsKey(field)).SequenceEqual(promote.Order(StringComparer.Ordinal)), "Compaction catalog drift");
    passed++;

    using var validation = JsonDocument.Parse(File.ReadAllText(Path.Combine(oracle, "validation.json")));
    foreach (string kind in new[] { "fixtures", "emittedFixtures" })
    {
        if (!validation.RootElement.TryGetProperty(kind, out var observations) ||
            (kind == "emittedFixtures" && observations.GetArrayLength() == 0))
            continue;
        Require(observations.GetArrayLength() == fixtures.Length, "Missing validation observations");
        foreach (var observation in observations.EnumerateArray())
        {
            string? name = observation.GetProperty("fixture").GetString();
            Require(fixtures.Contains(name), "Unrecognized validation fixture");
            bool valid = name != "model-only";
            Require(observation.GetProperty("stagedValid").GetBoolean() == valid, name + ": staged validation classification");
            JsonElement native = observation.GetProperty("native");
            if (native.ValueKind != JsonValueKind.Null)
                Require((native.GetProperty("exitCode").GetInt32() == 0) == valid, name + ": native validation classification");
            passed++;
        }
    }
}

Console.WriteLine($"{passed} authored model checks passed.");
int yamlPassed = await YamlTests.RunAllAsync(cli);
Console.WriteLine($"{yamlPassed} YAML parser and CLI checks passed.");

async Task Invalid(Action<JsonArray> change, string code, string path)
{
    using var result = await Invoke("project-authored-model", Mutate(change), 1);
    var value = result.RootElement;
    var diagnostic = value.GetProperty("diagnostics")[0];
    Require(value.GetProperty("status").GetString() == "invalid_document_set" && !value.TryGetProperty("model", out _) &&
        diagnostic.GetProperty("code").GetString() == code && diagnostic.GetProperty("path").GetString() == path,
        $"Unexpected {path} failure: {value}");
    passed++;
}

string Mutate(Action<JsonArray> edit)
{
    var root = JsonNode.Parse(ReadRequest("singleton.request.json"))!;
    edit(root["documents"]!.AsArray());
    return root.ToJsonString();
}

async Task<JsonDocument> Invoke(string verb, string request, int expectedExit)
{
    var start = new ProcessStartInfo("dotnet")
    {
        UseShellExecute = false, RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true,
        StandardInputEncoding = new UTF8Encoding(false), StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8,
    };
    start.ArgumentList.Add(cli);
    start.ArgumentList.Add(verb);
    using var process = Process.Start(start)!;
    var stdout = process.StandardOutput.ReadToEndAsync();
    var stderr = process.StandardError.ReadToEndAsync();
    await process.StandardInput.WriteAsync(request);
    process.StandardInput.Close();
    await process.WaitForExitAsync();
    string output = await stdout;
    string errors = await stderr;
    Require(process.ExitCode == expectedExit && errors.Length == 0, $"{verb}: exit {process.ExitCode}; {output}{errors}");
    return JsonDocument.Parse(output);
}

static IEnumerable<string> Fields(JsonElement value) => value.EnumerateObject().Select(p => p.Name).Order(StringComparer.Ordinal);

string ReadRequest(string name)
{
    var root = JsonNode.Parse(File.ReadAllText(Path.Combine(fixtureDirectory, name)))!;
    foreach (var document in root["documents"]!.AsArray())
        document!["ManifestVersion"] = manifestVersion;
    return root.ToJsonString();
}

JsonDocument ReadJson(string directory, string name)
{
    string text = File.ReadAllText(Path.Combine(directory, name));
    // Adapt only the checked-in goldens. Oracle observations must remain unmodified.
    if (!string.Equals(Path.GetFullPath(directory), Path.GetFullPath(fixtureDirectory),
        OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal))
        return JsonDocument.Parse(text);
    var root = JsonNode.Parse(text)!;
    if (root is JsonArray documents)
        foreach (var document in documents)
            document!["ManifestVersion"] = manifestVersion;
    else if (root is JsonObject model && model.ContainsKey("manifestVersion"))
        model["manifestVersion"] = manifestVersion;
    return JsonDocument.Parse(root.ToJsonString());
}

static JsonElement GetRole(JsonElement documents, string role) =>
    documents.EnumerateArray().Single(document => document.GetProperty("ManifestType").GetString() == role);

static void EqualEffective(JsonElement expected, JsonElement actual, string label)
{
    var before = JsonObject.Create(expected)!;
    var after = JsonObject.Create(actual)!;
    foreach (string property in new[] { "installerDefaults", "sourceFormat" })
    {
        before.Remove(property);
        after.Remove(property);
    }
    Equal(JsonSerializer.SerializeToElement(before), JsonSerializer.SerializeToElement(after), label);
}

static void Equal(JsonElement expected, JsonElement actual, string label) =>
    Require(JsonElement.DeepEquals(expected, actual), $"{label}\nExpected: {expected}\nActual: {actual}");

static void Require(bool condition, string message)
{
    if (!condition)
        throw new InvalidOperationException(message);
}
