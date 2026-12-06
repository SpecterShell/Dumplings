// SPDX-License-Identifier: MIT
using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using static Dumplings.ManifestSdk.JsonSchemaIssueKind;

namespace Dumplings.ManifestSdk;

// Follows the supported rules in Data.YamlSchema/Libraries/Data/YamlSchema.psm1.
// The official schemas and their notices remain owned by WinGet.Manifest.
internal sealed class JsonSchemaEvaluator(IReadOnlyDictionary<string, JsonElement> schemas, JsonSchemaPropertyPolicy propertyPolicy)
{
    private const int MaximumDepth = 64;
    private const int MaximumWork = 262_144;
    private const int MaximumDiagnostics = 128;
    private static readonly UTF8Encoding PointerUtf8 = new(false, true);
    private readonly List<JsonSchemaDiagnostic> issues = [];
    private readonly HashSet<Address> audited = [];
    private readonly HashSet<(Address Schema, string Instance)> evaluatingReferences = [];
    private readonly Dictionary<Address, Node> references = [];
    private readonly Dictionary<string, Regex> patterns = new(StringComparer.Ordinal);
    private int work;

    public JsonSchemaValidationResult Validate(string schemaId, JsonElement instance)
    {
        try
        {
            schemas.TryGetValue(schemaId, out var value);
            var root = new Node(new(schemaId, ""), value);
            if (value.ValueKind == JsonValueKind.Undefined)
                Stop(Schema, root, "$ref", "SchemaNotRegistered", "");
            Audit(root, 0);
            AuditValue(root, instance, "", 0, Instance);
            Check(root, instance, "", 0, true);
        }
        catch (ValidationStopped stopped)
        {
            issues.Add(stopped.Diagnostic);
        }
        return new(issues.AsReadOnly());
    }

    private void Audit(Node node, int depth)
    {
        Step(node, "", depth);
        if (!audited.Add(node.Address) || node.Value.ValueKind is JsonValueKind.True or JsonValueKind.False)
            return;
        if (node.Value.ValueKind != JsonValueKind.Object)
            Stop(Schema, node, "", "InvalidSchemaShape", "");

        foreach (JsonProperty property in node.Value.EnumerateObject())
        {
            Step(node, "", depth);
            string key = property.Name;
            JsonElement value = property.Value;
            switch (key)
            {
                case "$schema":
                    if (String(value) != "http://json-schema.org/draft-07/schema#")
                        Stop(Schema, node, key, "UnsupportedDialect", "");
                    break;
                case "$id":
                    if (node.Address.Path.Length != 0)
                        Stop(Schema, node, key, "UnsupportedNestedId", "");
                    Require(node, key, String(value) is not null);
                    break;
                case "$comment" or "title" or "description":
                    Require(node, key, String(value) is not null);
                    break;
                case "default":
                    break;
                case "const":
                    AuditValue(node.Child(key, value), value, "", depth + 1, Schema);
                    break;
                case "definitions" or "properties":
                    Require(node, key, value.ValueKind == JsonValueKind.Object);
                    foreach (var child in value.EnumerateObject())
                        Audit(node.Child(key, child.Value).Child(child.Name, child.Value), depth + 1);
                    break;
                case "$ref":
                    Require(node, key, String(value) is not null);
                    Audit(Resolve(node, value.GetString()!), depth + 1);
                    break;
                case "oneOf":
                    Require(node, key, value.ValueKind == JsonValueKind.Array && value.GetArrayLength() > 0);
                    int i = 0;
                    foreach (var child in value.EnumerateArray())
                        Audit(node.Child(key, value).Child(Index(i++), child), depth + 1);
                    break;
                case "not" or "items" or "additionalProperties":
                    Audit(node.Child(key, value), depth + 1);
                    break;
                case "type":
                    Require(node, key, IsType(String(value)) || value.ValueKind == JsonValueKind.Array &&
                        value.GetArrayLength() is > 0 and <= 7 && value.EnumerateArray().All(type => IsType(String(type))));
                    break;
                case "enum":
                    Require(node, key, value.ValueKind == JsonValueKind.Array && value.GetArrayLength() > 0);
                    AuditValue(node.Child(key, value), value, "", depth + 1, Schema);
                    break;
                case "required":
                    Require(node, key, value.ValueKind == JsonValueKind.Array);
                    foreach (var item in value.EnumerateArray())
                    {
                        Step(node, "", depth);
                        Require(node, key, String(item) is not null);
                    }
                    break;
                case "minItems" or "maxItems" or "minLength" or "maxLength":
                    Require(node, key, value.ValueKind == JsonValueKind.Number && value.TryGetInt32(out int n) && n >= 0);
                    break;
                case "minimum" or "maximum":
                    Require(node, key, value.ValueKind == JsonValueKind.Number);
                    Number(value, node, key, "");
                    break;
                case "uniqueItems":
                    Require(node, key, value.ValueKind is JsonValueKind.True or JsonValueKind.False);
                    break;
                case "format":
                    if (String(value) is not ("date" or "long"))
                        Stop(Schema, node, key, "UnsupportedFormat", "");
                    break;
                case "pattern":
                    Require(node, key, String(value) is not null);
                    var pattern = value.GetString()!;
                    if (pattern.Length > 4096)
                        Stop(Limit, node, key, "PatternLengthExceeded", "");
                    if (!patterns.ContainsKey(pattern))
                    {
                        try { patterns.Add(pattern, new Regex(NormalizeTerminalAnchor(pattern), RegexOptions.ECMAScript | RegexOptions.CultureInvariant, TimeSpan.FromMilliseconds(50))); }
                        catch (ArgumentException) { Stop(Schema, node, key, "InvalidPattern", ""); }
                    }
                    break;
                default:
                    Stop(Schema, node, key, "UnsupportedKeyword", "");
                    break;
            }
        }
    }

    private void AuditValue(Node node, JsonElement value, string path, int depth, JsonSchemaIssueKind kind)
    {
        Step(node, path, depth);
        if (value.ValueKind == JsonValueKind.String && String(value) is null)
            Stop(kind, node, "", "InvalidString", path);
        // Bound numbers before structural equality, including numbers nested in enum and const.
        if (value.ValueKind == JsonValueKind.Number && !SchemaNumber.TryRead(value, out _))
        {
            if (kind == Schema)
                Stop(Limit, new Node(new(node.Address.Id, node.Address.Path + path), value), "", "NumberLimitExceeded", "");
            Stop(Limit, node, "", "NumberLimitExceeded", path);
        }
        if (value.ValueKind == JsonValueKind.Object)
            foreach (var field in value.EnumerateObject()) AuditValue(node, field.Value, Pointer(path, field.Name), depth + 1, kind);
        if (value.ValueKind == JsonValueKind.Array)
        {
            int index = 0;
            foreach (var item in value.EnumerateArray()) AuditValue(node, item, Pointer(path, Index(index++)), depth + 1, kind);
        }
    }

    private bool Check(Node node, JsonElement instance, string path, int depth, bool report)
    {
        Step(node, path, depth);
        if (node.Value.ValueKind == JsonValueKind.True)
            return true;
        if (node.Value.ValueKind == JsonValueKind.False)
            return Fail(report, node, "", "FalseSchema", path);

        // Draft-07 replaces a reference node with its target; sibling assertions do not apply.
        if (references.TryGetValue(node.Address, out var target))
        {
            if (!evaluatingReferences.Add((target.Address, path)))
                Stop(Schema, node, "$ref", "ReferenceCycle", path);
            try { return Check(target, instance, path, depth + 1, report); }
            finally { evaluatingReferences.Remove((target.Address, path)); }
        }

        bool valid = true;
        var schema = node.Value;
        if (schema.TryGetProperty("oneOf", out var alternatives))
        {
            int matches = 0, i = 0;
            foreach (var alternative in alternatives.EnumerateArray())
                if (Check(node.Child("oneOf", alternatives).Child(Index(i++), alternative), instance, path, depth + 1, false))
                    matches++;
            if (matches != 1)
                valid = Fail(report, node, "oneOf", "MatchCount", path);
        }
        if (schema.TryGetProperty("not", out var not) && Check(node.Child("not", not), instance, path, depth + 1, false))
            valid = Fail(report, node, "not", "ProhibitedMatch", path);

        if (schema.TryGetProperty("type", out var type) && !(type.ValueKind == JsonValueKind.Array
            ? type.EnumerateArray().Any(item => MatchesType(item.GetString()!, instance, node, path))
            : MatchesType(type.GetString()!, instance, node, path)))
            return Fail(report, node, "type", "TypeMismatch", path);
        if (schema.TryGetProperty("enum", out var allowed))
        {
            bool match = false;
            foreach (var item in allowed.EnumerateArray())
            {
                Step(node, path, depth);
                if (JsonElement.DeepEquals(instance, item)) { match = true; break; }
            }
            if (!match) valid = Fail(report, node, "enum", "NotAllowed", path);
        }
        if (schema.TryGetProperty("const", out var constant) && !JsonElement.DeepEquals(instance, constant))
            valid = Fail(report, node, "const", "NotEqual", path);

        return instance.ValueKind switch
        {
            JsonValueKind.Object => CheckObject(node, instance, path, depth, report) & valid,
            JsonValueKind.Array => CheckArray(node, instance, path, depth, report) & valid,
            JsonValueKind.String => CheckString(node, instance, path, report) & valid,
            JsonValueKind.Number => CheckNumber(node, instance, path, report) & valid,
            _ => valid,
        };
    }

    private bool CheckObject(Node node, JsonElement value, string path, int depth, bool report)
    {
        bool valid = true;
        bool strictNames = propertyPolicy == JsonSchemaPropertyPolicy.WinGet;
        var schema = node.Value;
        bool hasProperties = schema.TryGetProperty("properties", out var properties);
        bool hasAdditional = schema.TryGetProperty("additionalProperties", out var additional);
        Dictionary<string, string>? canonical = hasProperties && strictNames ? new(StringComparer.OrdinalIgnoreCase) : null;
        if (canonical is not null)
            foreach (var property in properties.EnumerateObject())
                if (!canonical.TryAdd(property.Name, property.Name))
                    Stop(Schema, node, "properties", "AmbiguousPropertyCasing", path);
        var present = new HashSet<string>(strictNames ? StringComparer.OrdinalIgnoreCase : StringComparer.Ordinal);
        foreach (var property in value.EnumerateObject())
        {
            Step(node, path, depth);
            present.Add(property.Name);
            string childPath = Pointer(path, property.Name);
            if (hasProperties && properties.TryGetProperty(property.Name, out var expected))
                valid &= Check(node.Child("properties", properties).Child(property.Name, expected), property.Value, childPath, depth + 1, report);
            else if (canonical is not null && canonical.TryGetValue(property.Name, out string? expectedName))
            {
                valid = Fail(report, node, "properties", "PropertyNameCase", childPath, property.Name, expectedName);
                valid &= Check(node.Child("properties", properties).Child(expectedName, properties.GetProperty(expectedName)), property.Value, childPath, depth + 1, report);
            }
            else if ((strictNames && hasProperties) || additional.ValueKind == JsonValueKind.False)
                valid = Fail(report, node, strictNames && hasProperties ? "properties" : "additionalProperties", "UnknownProperty", childPath, property.Name);
            else if (hasAdditional)
                valid &= Check(node.Child("additionalProperties", additional), property.Value, childPath, depth + 1, report);
        }
        if (schema.TryGetProperty("required", out var required))
            foreach (var item in required.EnumerateArray())
            {
                Step(node, path, depth);
                string name = item.GetString()!;
                if (!present.Contains(name))
                    valid = Fail(report, node, "required", "MissingProperty", Pointer(path, name), name);
            }
        return valid;
    }

    private bool CheckArray(Node node, JsonElement value, string path, int depth, bool report)
    {
        bool valid = CheckLength(node, value.GetArrayLength(), "Items", "TooFewItems", "TooManyItems", path, report);
        bool unique = node.Value.TryGetProperty("uniqueItems", out var flag) && flag.GetBoolean();
        bool hasItems = node.Value.TryGetProperty("items", out var items);
        if (!unique && !hasItems)
            return valid;
        HashSet<JsonElement>? seen = unique ? new(new InstanceEquality(this, node, path, depth)) : null;
        int i = 0;
        foreach (var item in value.EnumerateArray())
        {
            Step(node, path, depth);
            string childPath = Pointer(path, Index(i++));
            if (seen is not null && !seen.Add(item))
                valid = Fail(report, node, "uniqueItems", "DuplicateItem", childPath);
            if (hasItems)
                valid &= Check(node.Child("items", items), item, childPath, depth + 1, report);
        }
        return valid;
    }

    private bool CheckString(Node node, JsonElement value, string path, bool report)
    {
        string? text = String(value);
        if (text is null)
            return Fail(report, node, "", "InvalidString", path);
        var schema = node.Value;
        bool valid = true;
        if (schema.TryGetProperty("minLength", out _) || schema.TryGetProperty("maxLength", out _))
        {
            int length = 0;
            foreach (Rune _ in text.EnumerateRunes()) length++;
            valid = CheckLength(node, length, "Length", "TooShort", "TooLong", path, report);
        }
        if (schema.TryGetProperty("pattern", out var pattern))
        {
            try
            {
                if (!patterns[pattern.GetString()!].IsMatch(text))
                    valid = Fail(report, node, "pattern", "PatternMismatch", path);
            }
            catch (RegexMatchTimeoutException) { Stop(Limit, node, "pattern", "PatternTimeout", path); }
        }
        if (schema.TryGetProperty("format", out var format) && format.GetString() == "date" &&
            !DateOnly.TryParseExact(text, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out _))
            valid = Fail(report, node, "format", "InvalidDate", path);
        return valid;
    }

    private bool CheckNumber(Node node, JsonElement value, string path, bool report)
    {
        var schema = node.Value;
        bool hasMin = schema.TryGetProperty("minimum", out var min);
        bool hasMax = schema.TryGetProperty("maximum", out var max);
        bool longFormat = schema.TryGetProperty("format", out var format) && format.GetString() == "long";
        if (!hasMin && !hasMax && !longFormat)
            return true;
        var number = Number(value, node, "", path);
        bool valid = true;
        if (hasMin && number.CompareTo(Number(min, node, "minimum", path)) < 0)
            valid = Fail(report, node, "minimum", "BelowMinimum", path);
        if (hasMax && number.CompareTo(Number(max, node, "maximum", path)) > 0)
            valid = Fail(report, node, "maximum", "AboveMaximum", path);
        if (longFormat && (!number.IsInteger || number.CompareTo(new(-1, 19, "9223372036854775808")) < 0 ||
            number.CompareTo(new(1, 19, "9223372036854775807")) > 0))
            valid = Fail(report, node, "format", "InvalidLong", path);
        return valid;
    }

    private bool CheckLength(Node node, int length, string suffix, string minimumReason, string maximumReason, string path, bool report)
    {
        bool valid = true;
        if (node.Value.TryGetProperty("min" + suffix, out var min) && length < min.GetInt32())
            valid = Fail(report, node, "min" + suffix, minimumReason, path);
        if (node.Value.TryGetProperty("max" + suffix, out var max) && length > max.GetInt32())
            valid = Fail(report, node, "max" + suffix, maximumReason, path);
        return valid;
    }

    private Node Resolve(Node node, string reference)
    {
        if (reference.Length > 4096)
            Stop(Limit, node, "$ref", "ReferenceLengthExceeded", "");
        int separator = reference.IndexOf('#');
        string source = separator < 0 ? reference : reference[..separator];
        if (source.Length == 0)
            source = node.Address.Id;
        // Standalone URI parsing can treat leading slash paths as absolute file paths.
        else if ((source[0] == '/' || !Uri.TryCreate(source, UriKind.Absolute, out _)) &&
            Uri.TryCreate(node.Address.Id, UriKind.Absolute, out var origin) && Uri.TryCreate(origin, source, out var relative))
            source = relative.AbsoluteUri;
        if (!schemas.TryGetValue(source, out var root))
            Stop(Schema, node, "$ref", "SchemaNotRegistered", "");

        var target = new Node(new(source, ""), root);
        string fragment = separator < 0 ? "" : DecodePointerFragment(node, reference[(separator + 1)..]);
        if (fragment.Length != 0)
        {
            if (fragment[0] != '/')
                Stop(Schema, node, "$ref", "InvalidPointer", "");
            foreach (string part in fragment[1..].Split('/'))
            {
                Step(node, "", 0);
                for (int i = 0; i < part.Length; i++)
                    if (part[i] == '~' && (i + 1 == part.Length || part[i + 1] is not ('0' or '1')))
                        Stop(Schema, node, "$ref", "InvalidPointer", "");
                string segment = part.Replace("~1", "/", StringComparison.Ordinal).Replace("~0", "~", StringComparison.Ordinal);
                var value = target.Value;
                if (value.ValueKind == JsonValueKind.Object && value.TryGetProperty(segment, out var child))
                    target = target.Child(segment, child);
                else if (value.ValueKind == JsonValueKind.Array && int.TryParse(segment, NumberStyles.None, CultureInfo.InvariantCulture, out int index) &&
                    Index(index) == segment && index < value.GetArrayLength())
                    target = target.Child(segment, value[index]);
                else
                    Stop(Schema, node, "$ref", "PointerNotFound", "");
            }
        }
        references.Add(node.Address, target);
        return target;
    }

    private static string DecodePointerFragment(Node node, string fragment)
    {
        int offset = fragment.IndexOf('%');
        if (offset < 0)
            return fragment;

        // Uri.UnescapeDataString leaves malformed UTF-8 escaped. Reject it rather than matching a literal key.
        Span<byte> bytes = stackalloc byte[fragment.Length / 3];
        while (offset < fragment.Length)
        {
            if (fragment[offset] != '%') { offset++; continue; }
            int count = 0;
            do
            {
                if (fragment.Length - offset < 3 || !char.IsAsciiHexDigit(fragment[offset + 1]) || !char.IsAsciiHexDigit(fragment[offset + 2]))
                    Stop(Schema, node, "$ref", "InvalidPointer", "");
                bytes[count++] = byte.Parse(fragment.AsSpan(offset + 1, 2), NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture);
                offset += 3;
            } while (offset < fragment.Length && fragment[offset] == '%');
            try { PointerUtf8.GetCharCount(bytes[..count]); }
            catch (DecoderFallbackException) { Stop(Schema, node, "$ref", "InvalidPointer", ""); }
        }
        return Uri.UnescapeDataString(fragment);
    }

    private static string NormalizeTerminalAnchor(string pattern)
    {
        // .NET accepts a final LF before '$' even in ECMAScript mode; the WinGet patterns anchor to absolute end.
        if (!pattern.EndsWith('$'))
            return pattern;
        int escapes = 0;
        for (int i = pattern.Length - 2; i >= 0 && pattern[i] == '\\'; i--)
            escapes++;
        return (escapes & 1) == 0 ? pattern[..^1] + @"\z" : pattern;
    }

    private static bool IsType(string? type) => type is "null" or "boolean" or "object" or "array" or "number" or "integer" or "string";

    private static bool MatchesType(string type, JsonElement value, Node node, string path) => type switch
    {
        "null" => value.ValueKind == JsonValueKind.Null,
        "boolean" => value.ValueKind is JsonValueKind.True or JsonValueKind.False,
        "object" => value.ValueKind == JsonValueKind.Object,
        "array" => value.ValueKind == JsonValueKind.Array,
        "number" => value.ValueKind == JsonValueKind.Number,
        "integer" => value.ValueKind == JsonValueKind.Number && Number(value, node, "type", path).IsInteger,
        "string" => value.ValueKind == JsonValueKind.String,
        _ => false,
    };

    private static SchemaNumber Number(JsonElement value, Node node, string keyword, string path)
    {
        if (!SchemaNumber.TryRead(value, out var number))
            Stop(Limit, node, keyword, "NumberLimitExceeded", path);
        return number;
    }

    private static string? String(JsonElement value)
    {
        if (value.ValueKind != JsonValueKind.String) return null;
        try { return value.GetString(); }
        catch (InvalidOperationException) { return null; }
    }

    private void Step(Node node, string path, int depth)
    {
        if (depth > MaximumDepth)
            Stop(Limit, node, "", "MaximumDepth", path);
        if (++work > MaximumWork)
            Stop(Limit, node, "", "MaximumWork", path);
    }

    private bool Fail(bool report, Node node, string keyword, string reason, string path, string? property = null, string? expectedName = null)
    {
        if (report)
        {
            if (issues.Count == MaximumDiagnostics - 1)
                Stop(Limit, node, keyword, "MaximumDiagnostics", path);
            issues.Add(Diagnostic(Instance, node, keyword, reason, path, property, expectedName));
        }
        return false;
    }

    private static JsonSchemaDiagnostic Diagnostic(JsonSchemaIssueKind kind, Node node, string keyword, string reason, string path,
        string? property = null, string? expectedName = null) => new(kind, keyword, reason, path, node.Address.Id,
            keyword.Length == 0 ? node.Address.Path : Pointer(node.Address.Path, keyword), property, expectedName);

    private static void Require(Node node, string keyword, bool condition)
    {
        if (!condition) Stop(Schema, node, keyword, "InvalidKeywordValue", "");
    }

    [System.Diagnostics.CodeAnalysis.DoesNotReturn]
    private static void Stop(JsonSchemaIssueKind kind, Node node, string keyword, string reason, string path) =>
        throw new ValidationStopped(Diagnostic(kind, node, keyword, reason, path));

    private static string Pointer(string root, string segment) => root + "/" + segment.Replace("~", "~0", StringComparison.Ordinal).Replace("/", "~1", StringComparison.Ordinal);
    private static string Index(int index) => index.ToString(CultureInfo.InvariantCulture);

    private readonly record struct Address(string Id, string Path);
    private readonly record struct Node(Address Address, JsonElement Value)
    {
        public Node Child(string key, JsonElement value) => new(new(Address.Id, Pointer(Address.Path, key)), value);
    }

    private sealed class ValidationStopped(JsonSchemaDiagnostic diagnostic) : Exception
    {
        public JsonSchemaDiagnostic Diagnostic { get; } = diagnostic;
    }

    // Hash structural values without object key order or numeric spelling affecting equality.
    private sealed class InstanceEquality(JsonSchemaEvaluator owner, Node node, string path, int depth) : IEqualityComparer<JsonElement>
    {
        public bool Equals(JsonElement x, JsonElement y) => JsonElement.DeepEquals(x, y);
        public int GetHashCode(JsonElement value) => Hash(value, depth);

        private int Hash(JsonElement value, int level)
        {
            owner.Step(node, path, level);
            switch (value.ValueKind)
            {
                case JsonValueKind.Number: return Number(value, node, "uniqueItems", path).GetHashCode();
                case JsonValueKind.String:
                    string? text = String(value);
                    if (text is null) Stop(Instance, node, "uniqueItems", "InvalidString", path);
                    return StringComparer.Ordinal.GetHashCode(text);
                case JsonValueKind.Object:
                    int combined = 0;
                    foreach (var property in value.EnumerateObject())
                        combined = unchecked(combined + HashCode.Combine(property.Name, Hash(property.Value, level + 1)));
                    return combined;
                case JsonValueKind.Array:
                    var array = new HashCode();
                    foreach (var item in value.EnumerateArray()) array.Add(Hash(item, level + 1));
                    return array.ToHashCode();
                default: return (int)value.ValueKind;
            }
        }
    }
}
