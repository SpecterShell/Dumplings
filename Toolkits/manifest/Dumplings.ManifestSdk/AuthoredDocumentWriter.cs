using System.Text.Json;

namespace Dumplings.ManifestSdk;

public static class AuthoredDocumentWriter
{
    /// <summary>Emits a detached version, installer, default locale, and any additional locale documents.</summary>
    /// <remarks>Uses effective authored installers, not the model's original root defaults. Does not optimize
    /// metadata, add runtime defaults, expand locale fallbacks, validate against schemas, or write YAML.</remarks>
    /// <exception cref="ArgumentException">The model is not an emittable supported document set.</exception>
    public static JsonElement Write(AuthoredManifest model)
    {
        ArgumentNullException.ThrowIfNull(model);
        if (!AuthoredManifest.IsSupportedManifestVersion(model.ManifestVersion) ||
            string.IsNullOrWhiteSpace(model.PackageIdentifier) || string.IsNullOrWhiteSpace(model.PackageVersion) ||
            model.Installers is null || model.Installers.Count is < 1 or > AuthoredManifest.MaxInstallers ||
            model.Installers.Any(entry => entry.ValueKind != JsonValueKind.Object) ||
            model.Localizations is null || model.Localizations.Count > DocumentSet.MaxDocuments - 3)
            throw new ArgumentException("Expected a supported authored model with a valid document shape.", nameof(model));
        if (model.UnclassifiedSingletonFields is { } unclassified &&
            (unclassified.ValueKind != JsonValueKind.Object || unclassified.EnumerateObject().Any()))
            throw new ArgumentException("Cannot assign unknown singleton fields to a multi-file document role.", nameof(model));

        string defaultLocale = ReadLocale(model.DefaultLocalization);
        var tags = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { defaultLocale };
        foreach (JsonElement locale in model.Localizations)
            if (!tags.Add(ReadLocale(locale)))
                throw new ArgumentException("Cannot emit duplicate authored locale tags.", nameof(model));

        var version = NewDocument("version");
        version["DefaultLocale"] = defaultLocale;
        AddExtensions(version, model.VersionExtensions, AuthoredManifest.IsVersionExtension);
        var installer = NewDocument("installer");
        if (!string.IsNullOrEmpty(model.Channel))
            installer["Channel"] = model.Channel;
        AddExtensions(installer, model.InstallerExtensions, name => AuthoredManifest.IsInstallerExtension(name, model.ManifestVersion));

        var effective = model.Installers.Select(entry => AuthoredManifest.Filter(entry, _ => true)).ToArray();
        var overrides = effective.Select(entry => new Dictionary<string, JsonElement>(entry, StringComparer.Ordinal)).ToArray();
        foreach (string key in effective[0].Keys)
            if (AuthoredManifest.IsCompactionCandidate(key, model.ManifestVersion) && effective.All(entry => AuthoredManifest.CanInherit(key, entry)) &&
                CompactProperty(key, overrides, AuthoredManifest.IsAtomicInstallerField(key), out JsonElement shared))
                installer[key] = shared;
        installer["Installers"] = overrides;

        var localization = NewLocale(model.DefaultLocalization, true);
        if (!string.IsNullOrEmpty(model.Moniker))
            localization["Moniker"] = model.Moniker;
        var documents = new List<Dictionary<string, object?>> { version, installer, localization };
        documents.AddRange(model.Localizations.Select(locale => NewLocale(locale, false)));
        return JsonSerializer.SerializeToElement(documents);

        Dictionary<string, object?> NewDocument(string role) => new(StringComparer.Ordinal)
        {
            ["PackageIdentifier"] = model.PackageIdentifier,
            ["PackageVersion"] = model.PackageVersion,
            ["ManifestType"] = role,
            ["ManifestVersion"] = model.ManifestVersion,
        };

        Dictionary<string, object?> NewLocale(JsonElement authored, bool isDefault)
        {
            var document = NewDocument(isDefault ? "defaultLocale" : "locale");
            foreach (JsonProperty field in authored.EnumerateObject())
                if (AuthoredManifest.IsLocaleContent(field.Name) && (!isDefault || field.Name != "Moniker"))
                    document[field.Name] = field.Value;
            return document;
        }

        static string ReadLocale(JsonElement authored)
        {
            if (authored.ValueKind == JsonValueKind.Object && authored.TryGetProperty("PackageLocale", out var value) &&
                value.ValueKind == JsonValueKind.String && value.GetString() is { } locale && !string.IsNullOrWhiteSpace(locale))
                return locale;
            throw new ArgumentException("Each authored localization must specify a PackageLocale.", nameof(model));
        }

        static void AddExtensions(Dictionary<string, object?> document, JsonElement? extensions, Func<string, bool> include)
        {
            if (extensions is not { } fields)
                return;
            if (fields.ValueKind != JsonValueKind.Object)
                throw new ArgumentException("Document extensions must be an object.", nameof(model));
            foreach (JsonProperty field in fields.EnumerateObject())
                if (include(field.Name))
                    document[field.Name] = field.Value;
        }
    }

    private static bool CompactProperty(string key, Dictionary<string, JsonElement>[] entries, bool atomic, out JsonElement shared)
    {
        shared = default;
        if (entries.Any(entry => !entry.ContainsKey(key)))
            return false;

        var first = entries[0][key];
        if (!atomic && first.ValueKind == JsonValueKind.Object && entries.All(entry => entry[key].ValueKind == JsonValueKind.Object))
        {
            var children = entries.Select(entry => AuthoredManifest.Filter(entry[key], _ => true)).ToArray();
            var common = new Dictionary<string, JsonElement>(StringComparer.Ordinal);
            foreach (string child in children[0].Keys.ToArray())
                if (CompactProperty(child, children, false, out var atom))
                    common.Add(child, atom);
            // Keep authored empty objects when nothing moved; dropping them changes the model's shape.
            if (common.Count == 0)
                return false;
            for (int i = 0; i < entries.Length; i++)
            {
                if (children[i].Count == 0)
                    entries[i].Remove(key);
                else
                    entries[i][key] = JsonSerializer.SerializeToElement(children[i]);
            }
            shared = JsonSerializer.SerializeToElement(common);
            return true;
        }

        if (entries.Any(entry => !JsonElement.DeepEquals(first, entry[key])))
            return false;
        foreach (var entry in entries)
            entry.Remove(key);
        shared = first;
        return true;
    }
}
