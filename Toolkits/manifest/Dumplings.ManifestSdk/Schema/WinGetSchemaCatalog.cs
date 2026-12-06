// SPDX-License-Identifier: MIT
using System.Globalization;
using System.Text.Json;

namespace Dumplings.ManifestSdk;

/// <summary>Selects WinGet draft-07 schemas from an injected copy of the canonical schema catalog.</summary>
public sealed class WinGetSchemaCatalog
{
    private const string Prefix = "https://aka.ms/winget-manifest.";
    private const string Suffix = ".schema.json";
    private static readonly Version Preview = new(0, 1, 0);
    private readonly Dictionary<(string Role, Version Revision), string> ids = [];
    private readonly Version[] revisions;

    public OfflineJsonSchemaRegistry Registry { get; }

    /// <summary>Registers exact resource IDs from the provided official documents. No assets are built into the SDK.</summary>
    public WinGetSchemaCatalog(IEnumerable<JsonElement> documents)
    {
        ArgumentNullException.ThrowIfNull(documents);
        List<KeyValuePair<string, JsonElement>> entries = [];
        foreach (JsonElement document in documents)
        {
            if (entries.Count == OfflineJsonSchemaRegistry.MaximumSchemas || !TryIdentify(document, out string? id, out string role, out var version)
                || !ids.TryAdd((role, version!), id!))
                throw new ArgumentException("Expected distinct official WinGet schema IDs.", nameof(documents));
            entries.Add(new(id!, document));
        }
        Registry = new(entries);
        revisions = ids.Keys.Select(key => key.Revision).Distinct().OrderDescending().ToArray();
    }

    /// <summary>Finds the nearest registered revision at or below the declared version. Returns null for an unavailable role.</summary>
    /// <remarks>Once a revision is selected, the catalog does not fall back to an older file for a missing role.
    /// Preview requests (major version zero) require the preview role. Version text must have two or three ASCII numeric components.</remarks>
    public string? ResolveSchemaId(string manifestType, string manifestVersion)
    {
        if (!TryVersion(manifestVersion, out var version))
            return null;
        if (version!.Major == 0)
            return manifestType == "preview" ? ids.GetValueOrDefault(("preview", Preview)) : null;
        if (!IsModernRole(manifestType))
            return null;
        Version? floor = revisions.FirstOrDefault(candidate => candidate.Major == 1 && candidate <= version);
        return floor is null ? null : ids.GetValueOrDefault((manifestType, floor));
    }

    private static bool TryIdentify(JsonElement document, out string? id, out string role, out Version? version)
    {
        role = "preview";
        version = null;
        id = document.ValueKind == JsonValueKind.Object && document.TryGetProperty("$id", out var value) && value.ValueKind == JsonValueKind.String
            ? value.GetString() : null;
        if (id is null || !id.StartsWith(Prefix, StringComparison.Ordinal) || !id.EndsWith(Suffix, StringComparison.Ordinal) ||
            id.Length <= Prefix.Length + Suffix.Length)
            return false;
        string rest = id[Prefix.Length..^Suffix.Length];
        if (rest == "0.1.0") { version = Preview; return true; }
        int dot = rest.IndexOf('.');
        if (dot < 0)
            return false;
        role = rest[..dot];
        if (role == "defaultlocale") role = "defaultLocale";
        return IsModernRole(role) && TryVersion(rest[(dot + 1)..], out version) && version!.Major == 1;
    }

    private static bool IsModernRole(string type) => type is "version" or "installer" or "defaultLocale" or "locale" or "singleton";

    private static bool TryVersion(string? text, out Version? result)
    {
        result = null;
        if (string.IsNullOrWhiteSpace(text) || text.Length > 32)
            return false;
        string[] parts = text.Split('.');
        if (parts.Length is < 2 or > 3 || parts.Any(part => part.Length == 0 || part.Any(ch => !char.IsAsciiDigit(ch))))
            return false;
        if (!int.TryParse(parts[0], NumberStyles.None, CultureInfo.InvariantCulture, out int major) || major > 1 ||
            !int.TryParse(parts[1], NumberStyles.None, CultureInfo.InvariantCulture, out int minor))
            return false;
        int patch = 0;
        if (parts.Length == 3 && !int.TryParse(parts[2], NumberStyles.None, CultureInfo.InvariantCulture, out patch))
            return false;
        result = new(major, minor, patch);
        return true;
    }
}
