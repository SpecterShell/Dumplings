using System.Text.Json;

namespace Dumplings.ManifestSdk;

public sealed record DocumentSetDiagnostic(
    string Code, string Path, string? RelatedPath = null, string? DocumentType = null);

public static class DocumentSet
{
    public const int MaxDocuments = 128;

    private static readonly string[] IdentityFields = ["PackageIdentifier", "PackageVersion", "ManifestVersion"];
    private static readonly string[] RequiredTypes = ["version", "installer", "defaultLocale"];

    /// <summary>
    /// Checks consistency of an already parsed manifest array without interpreting its other fields.
    /// JSON object keys must be unique (parse with AllowDuplicateProperties = false).
    /// </summary>
    /// <exception cref="ArgumentException">The input is not an array of 1 to 128 documents.</exception>
    public static IReadOnlyList<DocumentSetDiagnostic> Validate(JsonElement documents)
    {
        if (documents.ValueKind != JsonValueKind.Array || documents.GetArrayLength() is < 1 or > MaxDocuments)
            throw new ArgumentException($"Expected an array of 1 to {MaxDocuments} documents.", nameof(documents));

        List<DocumentSetDiagnostic> issues = [];
        List<Document> parsed = [];
        int index = 0;
        foreach (JsonElement document in documents.EnumerateArray())
        {
            string path = FormattableString.Invariant($"/documents/{index++}");
            if (document.ValueKind != JsonValueKind.Object)
            {
                issues.Add(new("invalid_document", path));
                continue;
            }

            string? type = ReadField(document, path, "ManifestType", issues);
            if (type is not (null or "singleton" or "version" or "installer" or "defaultLocale" or "locale"))
                issues.Add(new("unsupported_manifest_type", path + "/ManifestType"));

            string?[] identity = new string?[IdentityFields.Length];
            for (int i = 0; i < IdentityFields.Length; i++)
                identity[i] = ReadField(document, path, IdentityFields[i], issues);

            string? locale = type switch
            {
                "version" => ReadField(document, path, "DefaultLocale", issues),
                "singleton" or "defaultLocale" or "locale" => ReadField(document, path, "PackageLocale", issues),
                _ => null,
            };
            parsed.Add(new(path, type, identity, locale));
        }

        if (documents.GetArrayLength() == 1 && parsed.Count == 1 && parsed[0].Type == "singleton")
            return issues.ToArray();

        Dictionary<string, List<Document>> roles = new(StringComparer.Ordinal);
        foreach (string type in RequiredTypes)
            roles.Add(type, []);

        // Locale identity follows the existing ordinal consistency check, not locale canonicalization.
        Dictionary<string, string> locales = new(StringComparer.Ordinal);
        foreach (Document document in parsed)
        {
            if (document.Type == "singleton")
                issues.Add(new("singleton_in_document_set", document.Path + "/ManifestType"));
            if (document.Type is not null && roles.TryGetValue(document.Type, out var matches))
            {
                if (matches.Count > 0)
                    issues.Add(new("duplicate_manifest_type", document.Path + "/ManifestType",
                        matches[0].Path + "/ManifestType"));
                matches.Add(document);
            }
            if ((document.Type is "defaultLocale" or "locale") && document.Locale is not null)
            {
                string path = document.Path + "/PackageLocale";
                if (!locales.TryAdd(document.Locale, path))
                    issues.Add(new("duplicate_locale", path, locales[document.Locale]));
            }
        }

        foreach (string type in RequiredTypes)
            if (roles[type].Count == 0)
                issues.Add(new("missing_manifest_type", "/documents", DocumentType: type));

        // A unique version document is the anchor even if it came last in the request.
        Document? version = roles["version"].Count == 1 ? roles["version"][0] : null;
        for (int i = 0; i < IdentityFields.Length; i++)
        {
            Document? reference = version?.Identity[i] is not null
                ? version
                : parsed.Find(document => document.Identity[i] is not null);
            if (reference is null)
                continue;

            string field = "/" + IdentityFields[i];
            foreach (Document document in parsed)
                if (document.Identity[i] is { } value && !string.Equals(value, reference.Identity[i], StringComparison.Ordinal))
                    issues.Add(new("inconsistent_identity", document.Path + field, reference.Path + field));
        }

        if (version?.Locale is not null && roles["defaultLocale"].Count == 1 &&
            roles["defaultLocale"][0] is { Locale: not null } defaultLocale &&
            !string.Equals(version.Locale, defaultLocale.Locale, StringComparison.Ordinal))
            issues.Add(new("inconsistent_default_locale", defaultLocale.Path + "/PackageLocale",
                version.Path + "/DefaultLocale"));

        return issues.ToArray();
    }

    private static string? ReadField(JsonElement document, string path, string field, List<DocumentSetDiagnostic> issues)
    {
        if (!document.TryGetProperty(field, out JsonElement value))
        {
            issues.Add(new("missing_field", path + "/" + field));
            return null;
        }

        if (value.ValueKind == JsonValueKind.String)
        {
            try
            {
                string? text = value.GetString();
                if (!string.IsNullOrWhiteSpace(text))
                    return text;
            }
            catch (InvalidOperationException)
            {
                // JsonDocument can retain a string with an unpaired escaped surrogate until decoded.
            }
        }

        issues.Add(new("invalid_field", path + "/" + field));
        return null;
    }

    private sealed record Document(string Path, string? Type, string?[] Identity, string? Locale);
}
