using System.Text.Json;

namespace Dumplings.ManifestSdk;

/// <summary>A detached projection of authored values, without WinGet runtime defaults.</summary>
public sealed record AuthoredManifest(
    string PackageIdentifier, string PackageVersion, string ManifestVersion, string? Channel, string? Moniker,
    JsonElement InstallerDefaults, IReadOnlyList<JsonElement> Installers, JsonElement DefaultLocalization,
    IReadOnlyList<JsonElement> Localizations, string SourceFormat)
{
    public JsonElement? VersionExtensions { get; init; }
    public JsonElement? InstallerExtensions { get; init; }
    public JsonElement? UnclassifiedSingletonFields { get; init; }

    internal const int MaxInstallers = 1024;
    private const int MaxRepeatedDefaultCharacters = 4 * 1024 * 1024;

    // Field names from the production 1.28 installer entry and defaultLocale schemas.
    // These classify authored data; they are not a schema validator.
    private static readonly HashSet<string> InstallerFields = new(StringComparer.Ordinal)
    {
        "InstallerLocale", "Platform", "MinimumOSVersion", "Architecture", "InstallerType", "NestedInstallerType",
        "NestedInstallerFiles", "Scope", "InstallerUrl", "InstallerSha256", "SignatureSha256", "InstallModes",
        "InstallerSwitches", "InstallerSuccessCodes", "ExpectedReturnCodes", "UpgradeBehavior", "Commands", "Protocols",
        "FileExtensions", "Dependencies", "PackageFamilyName", "ProductCode", "Capabilities", "RestrictedCapabilities",
        "Markets", "InstallerAbortsTerminal", "ReleaseDate", "InstallLocationRequired", "RequireExplicitUpgrade",
        "DisplayInstallWarnings", "UnsupportedOSArchitectures", "UnsupportedArguments", "AppsAndFeaturesEntries",
        "ElevationRequirement", "InstallationMetadata", "DownloadCommandProhibited", "RepairBehavior",
        "ArchiveBinariesDependOnPath", "Authentication", "DesiredStateConfiguration",
    };

    private static readonly HashSet<string> SingletonLocaleFields = new(StringComparer.Ordinal)
    {
        "PackageLocale", "Publisher", "PublisherUrl", "PublisherSupportUrl", "PrivacyUrl", "Author", "PackageName",
        "PackageUrl", "License", "LicenseUrl", "Copyright", "CopyrightUrl", "ShortDescription", "Description", "Tags",
        "Agreements", "ReleaseNotes", "ReleaseNotesUrl", "PurchaseUrl", "InstallationNotes", "Documentations", "Icons",
    };

    private static readonly string[] DependencyFields =
        ["WindowsFeatures", "WindowsLibraries", "PackageDependencies", "ExternalDependencies"];

    // Order matters when reading: the nested type determines ARP applicability, and effective ARP may permit PFN.
    private static readonly string[] SpecialInstallerFields =
        ["NestedInstallerType", "NestedInstallerFiles", "AppsAndFeaturesEntries", "PackageFamilyName", "ProductCode", "Dependencies"];

    internal static bool IsSupportedManifestVersion(string version) => version is "1.12.0" or "1.28.0";

    // The two qualified schema catalogs differ only by this 1.28 installer field.
    // Unknown root fields retain their original document role rather than becoming defaults.
    private static bool IsInstallerField(string name, string version) => InstallerFields.Contains(name) &&
        (name != "DesiredStateConfiguration" || version == "1.28.0");

    internal static bool IsCompactionCandidate(string name, string version) => IsInstallerField(name, version) &&
        name is not ("Architecture" or "InstallerUrl" or "InstallerSha256" or "SignatureSha256");

    internal static bool IsAtomicInstallerField(string name) => Array.IndexOf(SpecialInstallerFields, name) >= 0;

    /// <summary>Projects a parsed 1.12 or 1.28 singleton or multi-file set into authored values.</summary>
    /// <remarks>Use the same input limits and unique JSON keys as <see cref="DocumentSet.Validate"/>.
    /// The result does not depend on the lifetime of the input JSON.</remarks>
    public static AuthoredManifestProjection Project(JsonElement documents)
    {
        IReadOnlyList<DocumentSetDiagnostic> issues = DocumentSet.Validate(documents);
        if (issues.Count != 0)
            return new(null, issues);
        if (FindInvalidString(documents) is { } invalidString)
            return Invalid("invalid_field", "/documents" + invalidString);

        var indexed = documents.EnumerateArray().Select((document, index) =>
            (Document: document, Path: FormattableString.Invariant($"/documents/{index}"))).ToArray();
        bool singleton = indexed.Length == 1;
        var (version, versionPath) = singleton ? indexed[0] : indexed.Single(row => IsType(row.Document, "version"));
        var (installer, installerPath) = singleton ? indexed[0] : indexed.Single(row => IsType(row.Document, "installer"));
        var (defaultLocale, defaultPath) = singleton ? indexed[0] : indexed.Single(row => IsType(row.Document, "defaultLocale"));
        string manifestVersion = version.GetProperty("ManifestVersion").GetString()!;
        if (!IsSupportedManifestVersion(manifestVersion))
            return Invalid("unsupported_model_manifest_version", versionPath + "/ManifestVersion");

        string installersPath = installerPath + "/Installers";
        if (!installer.TryGetProperty("Installers", out JsonElement physical))
            return Invalid("missing_field", installersPath);
        if (physical.ValueKind != JsonValueKind.Array)
            return Invalid("invalid_field", installersPath);
        if (physical.GetArrayLength() > MaxInstallers)
            return Invalid("model_projection_limit", installersPath);

        if (!TryReadOptionalString(installer, "Channel", out string? channel))
            return Invalid("invalid_field", installerPath + "/Channel");
        if (!TryReadOptionalString(defaultLocale, "Moniker", out string? moniker))
            return Invalid("invalid_field", defaultPath + "/Moniker");

        var locales = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
        {
            [defaultLocale.GetProperty("PackageLocale").GetString()!] = defaultPath + "/PackageLocale",
        };
        var localizations = new List<JsonElement>();
        IEnumerable<(JsonElement Document, string Path)> localeEntries = indexed.Where(row => IsType(row.Document, "locale"));
        if (singleton && defaultLocale.TryGetProperty("Localization", out JsonElement localization) &&
            localization.ValueKind != JsonValueKind.Null)
        {
            if (localization.ValueKind != JsonValueKind.Array)
                return Invalid("invalid_field", defaultPath + "/Localization");
            localeEntries = localization.EnumerateArray().Select((item, index) =>
                (item, FormattableString.Invariant($"{defaultPath}/Localization/{index}")));
        }
        foreach (var (entry, path) in localeEntries)
        {
            if (entry.ValueKind != JsonValueKind.Object)
                return Invalid("invalid_field", path);
            if (!entry.TryGetProperty("PackageLocale", out JsonElement tag))
                return Invalid("missing_field", path + "/PackageLocale");
            if (string.IsNullOrWhiteSpace(ReadString(tag)))
                return Invalid("invalid_field", path + "/PackageLocale");
            if (!locales.TryAdd(tag.GetString()!, path + "/PackageLocale"))
                return Invalid("duplicate_locale", path + "/PackageLocale", locales[tag.GetString()!]);
            localizations.Add(singleton ? entry.Clone() : JsonSerializer.SerializeToElement(Filter(entry, IsLocaleContent)));
        }

        var defaults = Filter(installer, name => IsInstallerField(name, manifestVersion));
        // A compact input can otherwise multiply large root values across many installers.
        long repeatedCharacters = defaults.Sum(property => (long)property.Value.GetRawText().Length);
        if (repeatedCharacters * physical.GetArrayLength() > MaxRepeatedDefaultCharacters)
            return Invalid("model_projection_limit", installersPath);

        var installers = new JsonElement[physical.GetArrayLength()];
        int installerIndex = 0;
        foreach (JsonElement entry in physical.EnumerateArray())
        {
            if (entry.ValueKind != JsonValueKind.Object)
                return Invalid("invalid_field", FormattableString.Invariant($"{installersPath}/{installerIndex}"));
            installers[installerIndex++] = JsonSerializer.SerializeToElement(ApplyDefaults(defaults, entry));
        }

        return new(new AuthoredManifest(version.GetProperty("PackageIdentifier").GetString()!,
            version.GetProperty("PackageVersion").GetString()!, manifestVersion, channel, moniker,
            JsonSerializer.SerializeToElement(defaults), Array.AsReadOnly(installers),
            JsonSerializer.SerializeToElement(Filter(defaultLocale,
                singleton ? SingletonLocaleFields.Contains : name => name != "Moniker" && IsLocaleContent(name))),
            localizations.AsReadOnly(), singleton ? "Singleton" : "MultiFile")
        {
            VersionExtensions = singleton ? null : CollectExtensions(version, IsVersionExtension),
            InstallerExtensions = singleton ? null : CollectExtensions(installer, name => IsInstallerExtension(name, manifestVersion)),
            UnclassifiedSingletonFields = singleton ? CollectExtensions(installer, name => IsUnclassifiedSingletonField(name, manifestVersion)) : null,
        }, []);
    }

    private static Dictionary<string, JsonElement> ApplyDefaults(Dictionary<string, JsonElement> defaults, JsonElement entry)
    {
        var effective = Merge(defaults, entry);
        foreach (string key in SpecialInstallerFields)
        {
            if (entry.TryGetProperty(key, out JsonElement own) && HasSpecialValue(key, own))
                effective[key] = own;
            else if (defaults.TryGetValue(key, out JsonElement root) && CanInherit(key, effective))
                effective[key] = root;
            else
                effective.Remove(key);
        }
        return effective;
    }

    private static bool HasSpecialValue(string key, JsonElement value) => key switch
    {
        "NestedInstallerFiles" or "AppsAndFeaturesEntries" => NonEmptyArray(value),
        "Dependencies" => value.ValueKind == JsonValueKind.Object &&
            DependencyFields.Any(field => value.TryGetProperty(field, out var dependency) && NonEmptyArray(dependency)),
        _ => !string.IsNullOrEmpty(ReadString(value)),
    };

    internal static bool CanInherit(string key, Dictionary<string, JsonElement> effective)
    {
        if (key is not ("NestedInstallerType" or "NestedInstallerFiles" or "AppsAndFeaturesEntries" or "PackageFamilyName" or "ProductCode"))
            return true;

        string outerType = CaseFold(effective.GetValueOrDefault("InstallerType"));
        bool archive = outerType == "zip";
        if (key is "NestedInstallerType" or "NestedInstallerFiles")
            return archive;

        string effectiveType = archive ? CaseFold(effective.GetValueOrDefault("NestedInstallerType")) : outerType;
        if (key is "AppsAndFeaturesEntries" or "ProductCode")
            return effectiveType is "exe" or "inno" or "msi" or "nullsoft" or "wix" or "burn" or "portable";

        return effectiveType is "appx" or "appxbundle" or "msix" or "msixbundle" or "msstore" or "pwa" ||
            effective.TryGetValue("AppsAndFeaturesEntries", out var arp) && arp.ValueKind == JsonValueKind.Array &&
            arp.EnumerateArray().Any(row => row.ValueKind == JsonValueKind.Object &&
                row.TryGetProperty("InstallerType", out var type) && CaseFold(type) is "appx" or "msix");
    }

    private static Dictionary<string, JsonElement> Merge(Dictionary<string, JsonElement> defaults, JsonElement entry)
    {
        var result = new Dictionary<string, JsonElement>(defaults, StringComparer.Ordinal);
        foreach (JsonProperty field in entry.EnumerateObject())
            result[field.Name] = field.Value.ValueKind == JsonValueKind.Object &&
                result.TryGetValue(field.Name, out JsonElement inherited) && inherited.ValueKind == JsonValueKind.Object
                ? JsonSerializer.SerializeToElement(Merge(Filter(inherited, _ => true), field.Value))
                : field.Value;
        return result;
    }

    internal static Dictionary<string, JsonElement> Filter(JsonElement value, Func<string, bool> include) =>
        value.EnumerateObject().Where(property => include(property.Name))
            .ToDictionary(property => property.Name, property => property.Value, StringComparer.Ordinal);

    private static JsonElement? CollectExtensions(JsonElement document, Func<string, bool> include)
    {
        var extensions = Filter(document, include);
        return extensions.Count == 0 ? null : JsonSerializer.SerializeToElement(extensions);
    }

    internal static bool IsVersionExtension(string name) => name != "DefaultLocale" && IsLocaleContent(name);
    internal static bool IsInstallerExtension(string name, string version) => name is not ("Channel" or "Installers") &&
        IsLocaleContent(name) && !IsInstallerField(name, version);

    private static bool IsUnclassifiedSingletonField(string name, string version) => name is not ("Moniker" or "Localization") &&
        !SingletonLocaleFields.Contains(name) && IsInstallerExtension(name, version);

    private static bool IsType(JsonElement document, string type) => document.GetProperty("ManifestType").GetString() == type;
    internal static bool IsLocaleContent(string name) =>
        name is not ("PackageIdentifier" or "PackageVersion" or "ManifestVersion" or "ManifestType");
    private static bool NonEmptyArray(JsonElement value) => value.ValueKind == JsonValueKind.Array && value.GetArrayLength() != 0;
    private static string CaseFold(JsonElement value) => ReadString(value)?.ToLowerInvariant() ?? "";

    private static bool TryReadOptionalString(JsonElement document, string name, out string? text)
    {
        text = null;
        if (!document.TryGetProperty(name, out var value) || value.ValueKind == JsonValueKind.Null)
            return true;
        text = ReadString(value);
        return text is not null;
    }

    private static string? ReadString(JsonElement value)
    {
        if (value.ValueKind != JsonValueKind.String)
            return null;
        try { return value.GetString(); }
        catch (InvalidOperationException) { return null; }
    }

    private static string? FindInvalidString(JsonElement value)
    {
        if (value.ValueKind == JsonValueKind.String)
            return ReadString(value) is null ? "" : null;
        if (value.ValueKind == JsonValueKind.Object)
        {
            foreach (JsonProperty property in value.EnumerateObject())
                if (FindInvalidString(property.Value) is { } child)
                    return "/" + property.Name.Replace("~", "~0", StringComparison.Ordinal)
                        .Replace("/", "~1", StringComparison.Ordinal) + child;
        }
        else if (value.ValueKind == JsonValueKind.Array)
        {
            int index = 0;
            foreach (JsonElement item in value.EnumerateArray())
            {
                if (FindInvalidString(item) is { } child)
                    return FormattableString.Invariant($"/{index}{child}");
                index++;
            }
        }
        return null;
    }

    private static AuthoredManifestProjection Invalid(string code, string path, string? relatedPath = null) =>
        new(null, [new(code, path, relatedPath)]);
}

public sealed record AuthoredManifestProjection(AuthoredManifest? Model, IReadOnlyList<DocumentSetDiagnostic> Diagnostics);
