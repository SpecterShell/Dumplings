// SPDX-License-Identifier: MIT
using System.Text.Json;

namespace Dumplings.ManifestSdk;

public enum JsonSchemaPropertyPolicy
{
    Schema,
    WinGet,
}

public enum JsonSchemaIssueKind
{
    Instance,
    Schema,
    Limit,
}

public sealed record JsonSchemaDiagnostic(JsonSchemaIssueKind Kind, string Keyword, string Reason,
    string InstancePath, string SchemaId, string SchemaPath, string? PropertyName = null, string? ExpectedName = null);

public sealed record JsonSchemaValidationResult(IReadOnlyList<JsonSchemaDiagnostic> Diagnostics)
{
    public bool IsValid => Diagnostics.Count == 0;
}

/// <summary>Owns detached schemas supplied by the caller. Resolution never opens files or makes network requests.</summary>
public sealed class OfflineJsonSchemaRegistry
{
    public const int MaximumSchemas = 128;
    private readonly Dictionary<string, JsonElement> schemas = new(StringComparer.Ordinal);

    /// <summary>Register exact document identifiers without a fragment. Parse schemas with unique JSON keys.</summary>
    public OfflineJsonSchemaRegistry(IEnumerable<KeyValuePair<string, JsonElement>> documents)
    {
        ArgumentNullException.ThrowIfNull(documents);
        foreach (var (id, schema) in documents)
        {
            if (schemas.Count == MaximumSchemas || string.IsNullOrWhiteSpace(id) || id.Contains('#') ||
                schema.ValueKind == JsonValueKind.Undefined || !schemas.TryAdd(id, schema.Clone()))
                throw new ArgumentException("Expected up to 128 distinct schema documents with fragment-free identifiers.", nameof(documents));
        }
    }

    /// <summary>Validates an already parsed value without coercion. Paths are RFC 6901 pointers, relative to their document roots.</summary>
    /// <remarks>Use unique JSON keys for both inputs. WinGet policy diagnoses unknown names and figures out case mismatches
    /// using ordinal case-insensitive lookup, without changing the source data. It is not full WinGet semantic validation.</remarks>
    public JsonSchemaValidationResult Validate(string schemaId, JsonElement instance,
        JsonSchemaPropertyPolicy propertyPolicy = JsonSchemaPropertyPolicy.Schema)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(schemaId);
        if (instance.ValueKind == JsonValueKind.Undefined || !Enum.IsDefined(propertyPolicy))
            throw new ArgumentException("Expected a parsed instance and a supported property policy.");
        return new JsonSchemaEvaluator(schemas, propertyPolicy).Validate(schemaId, instance);
    }
}
