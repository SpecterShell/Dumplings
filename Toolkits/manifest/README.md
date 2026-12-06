# Manifest SDK

This standalone .NET 10 library parses bounded WinGet manifest YAML documents with source spans, checks document-set consistency, and can read and re-emit the authored model for manifest versions `1.12.0` and `1.28.0`. A separate library API validates parsed JSON against injected offline schemas. YAML formatting/serialization, full installer semantics, and WinGet runtime defaults remain separate work.

## Run

From the repository root, build with the .NET 10 SDK. There are no package dependencies and the local NuGet configuration disables remote sources.

```sh
dotnet build Toolkits/manifest/Dumplings.ManifestSdk.Cli -c Release
```

On a POSIX shell:

```sh
dotnet Toolkits/manifest/Dumplings.ManifestSdk.Cli/bin/Release/net10.0/Dumplings.ManifestSdk.Cli.dll validate-document-set < Conformance/manifest-sdk/fixtures/valid.v1.json
```

On PowerShell 7.4 or later:

```powershell
Get-Content -Raw Conformance/manifest-sdk/fixtures/valid.v1.json | dotnet Toolkits/manifest/Dumplings.ManifestSdk.Cli/bin/Release/net10.0/Dumplings.ManifestSdk.Cli.dll validate-document-set
```

To deploy the CLI, copy the build output directory to the target machine and call the DLL with its .NET 10 runtime. There is no repository, PowerShell, or Windows dependency at runtime.

## Protocol v1

Pass one command and send a UTF-8 JSON object without a BOM to stdin. Its only members are `contractVersion` (the JSON integer `1`) and `documents` (an array of parsed manifest objects). The limit is 1,048,576 bytes including whitespace, 32 JSON container levels including the envelope, and 1 to 128 array entries. Duplicate property names anywhere in the JSON are rejected, including equivalent escape spellings. JSON comments and trailing commas are rejected.

`validate-document-set` checks the shared identity, roles, and locale tags. Each document must have nonblank strings for `ManifestType`, `PackageIdentifier`, `PackageVersion`, and `ManifestVersion`. A singleton must be the only document and include `PackageLocale`. Otherwise the set needs exactly one `version`, one `installer`, and one `defaultLocale` document. It may contain additional `locale` documents. The `version` document requires `DefaultLocale`, and locale documents require `PackageLocale`. The preflight compares locale tags ordinally and case-sensitively; the authored model also rejects case-insensitive locale duplicates.

`project-authored-model` returns a `model` with effective installers, the default localization, and explicitly authored additional locales. `compact-authored-document-set` returns a `documents` array in version, installer, default locale, then additional locale order. Both commands support exactly `1.12.0` and `1.28.0`. Field classification follows the selected revision. The writer recomputes root values from the effective installers, including common dictionary leaves. Arrays and dependency maps stay whole. Fields that cannot inherit safely stay on the installer entries.

The writer keeps additional locales sparse and retains extension fields in their original multi-file roles. It refuses to split a singleton with an unknown root field because that field has no known output role. It leaves tags and other arrays in authored order. PowerShell's explicit optimization and YAML formatting are separate operations.

Stdout contains one UTF-8 JSON line. The CLI emits no stderr for protocol or consistency errors.

```json
{"contractVersion":1,"status":"valid","diagnostics":[]}
```

| Exit code | Status | Meaning |
| --- | --- | --- |
| 0 | `valid` | The set passed the checks above. |
| 1 | `invalid_document_set` | The envelope was accepted but the document set failed a check. |
| 2 | `invalid_request` | The invocation, input stream, JSON, or request envelope was rejected. |

Each diagnostic has a `code` and a JSON Pointer `path` relative to the request. The empty pointer identifies the whole request. The optional `relatedPath` points to the other field in a mismatch or the first occurrence of a duplicate. The optional `documentType` names a missing role. Diagnostics do not echo user data.

| Code | Meaning |
| --- | --- |
| `invalid_command`, `input_error`, `input_too_large` | Wrong arguments, stdin read failed, or the byte limit was exceeded. |
| `invalid_json` | Unreadable JSON, including invalid UTF-8, a duplicate key, or excessive depth. |
| `invalid_request`, `unsupported_contract_version`, `document_count_out_of_range` | Wrong envelope shape, missing or unsupported version, or array count outside the limits. |
| `invalid_document`, `missing_field`, `invalid_field` | Entry is not an object, a required field is absent, or its value is not a decodable nonblank string. |
| `unsupported_manifest_type`, `singleton_in_document_set` | An unrecognized role, or a singleton in an array with other documents. |
| `missing_manifest_type`, `duplicate_manifest_type`, `duplicate_locale` | A required role is absent or repeated, or an exact locale string is repeated. |
| `inconsistent_identity`, `inconsistent_default_locale` | A shared identity field differs, or the default locale strings differ. |

The preflight lists field issues in document order, followed by singleton and duplicate issues, missing roles, identity mismatches, and any default-locale mismatch. A unique version document anchors each identity comparison when it supplies a valid value. Otherwise the first readable value is the anchor.

## Library and Tests

Reference `Dumplings.ManifestSdk` and call `DocumentSet.Validate(documents)` with the parsed array as a `JsonElement`. The library returns typed diagnostics with the same order and paths as the CLI. It rejects a non-array or out-of-range count with `ArgumentException`. Set `JsonDocumentOptions.AllowDuplicateProperties` to `false` when parsing. The caller owns the parsed JSON, byte limit, and depth limit.

Use `AuthoredManifest.Project(documents)` to read the model and `AuthoredDocumentWriter.Write(model)` to emit it. Both results survive disposal of the input JSON. Run the portable authored-model fixtures after building the CLI:

```sh
dotnet run --project Toolkits/manifest/tests -c Release -- Toolkits/manifest/Dumplings.ManifestSdk.Cli/bin/Release/net10.0/Dumplings.ManifestSdk.Cli.dll Toolkits/manifest/tests
```

The fixture runner uses only .NET. It exercises the library and launches the compiled CLI with actual redirected stdin, stdout, and stderr. After building the CLI, run:

```sh
dotnet run --project Conformance/manifest-sdk -c Release -- Toolkits/manifest/Dumplings.ManifestSdk.Cli/bin/Release/net10.0/Dumplings.ManifestSdk.Cli.dll Conformance/manifest-sdk
```

The standalone preflight suite uses the existing singleton in `Conformance/task-state/explicit-state.v1.json` and a multi-file fixture adapted from it. The failing fixture and generated cases pin the supported diagnostics and request limits. These preflight checks do not load schemas, download installers, or run WinGet.

## Bounded YAML Parser (M1)

`YamlParser` and `ManifestYamlLoader` parse single YAML documents and multi-file manifest directories directly in pure C# with no PowerShell or NuGet dependencies:

- **Encodings**: UTF-8 (with or without BOM), UTF-16 LE/BE (with or without BOM), and UTF-32 LE/BE with strict invalid-byte, unpaired-surrogate, and control-character diagnostics.
- **Source spans**: Every parsed node, key, value, and diagnostic carries a 1-based `SourceSpan` (`FilePath`, `StartLine`, `StartColumn`, `EndLine`, `EndColumn`), plus an RFC 6901 `YamlSourceMap` that enriches `DocumentSet` and `AuthoredManifest` diagnostics with exact `Span` and `RelatedSpan` locations.
- **WinGet lexical & scalar rules**: Duplicate mapping keys are rejected with both the duplicate and original spans; YAML anchors (`&`) and aliases (`*`) are rejected with explicit diagnostics; quoted and block scalars always remain strings (`"1.0"`, `'0123'`, `"true"`); unquoted WinGet boolean (`InstallerAbortsTerminal`, `InstallLocationRequired`, `RequireExplicitUpgrade`, `DisplayInstallWarnings`, `DownloadCommandProhibited`, `ArchiveBinariesDependOnPath`) and integer (`InstallerSuccessCodes`, `InstallerReturnCode`) fields resolve to typed JSON values while other unquoted scalars (such as `PackageVersion: 1.0`, `0123`, `ReleaseDate: 2024-02-29`, and `NO`) preserve exact string text.
- **Bounded limits**: Explicit `MaxBytes` (default 1 MiB), `MaxDepth` (default 32), `MaxNodes` (default 65,536), and `MaxDiagnostics` (default 128).

CLI YAML commands accept either a file/directory path argument or raw YAML on stdin (with optional `--file <name>`):

- `parse-yaml [path] [--file <name>] [--mode winget|core]` — parses YAML into detached JSON documents with file/header metadata (`status: "valid"` exit 0, `"invalid_yaml"` exit 1, `"invalid_request"` exit 2).
- `validate-yaml [path] [--file <name>]` — parses YAML and runs `DocumentSet.Validate`, attaching YAML source spans (`span` / `relatedSpan`) to diagnostics.
- `project-yaml-model [path] [--file <name>]` — parses YAML and projects `AuthoredManifest`.
- `compact-yaml-document-set [path] [--file <name>]` — parses YAML, projects `AuthoredManifest`, and emits compacted multi-file documents.

## Offline Schema API

`OfflineJsonSchemaRegistry` takes parsed schemas keyed by resource ID. It resolves local JSON Pointers and explicitly registered document references. It does not have a file resolver or HTTP client. `WinGetSchemaCatalog` reads the `$id` of each supplied WinGet schema and selects the nearest registered revision for a requested role. A missing role at that revision does not fall back to an older file. The schema files and license notices stay in `WinGet.Manifest`.

```csharp
var catalog = new WinGetSchemaCatalog(parsedSchemas);
string id = catalog.ResolveSchemaId("installer", "1.28.0") ?? throw new InvalidOperationException();
var result = catalog.Registry.Validate(id, parsedManifest, JsonSchemaPropertyPolicy.WinGet);
```

The draft-07 subset covers Boolean schemas, `$ref`, `type`, `required`, `properties`, `additionalProperties`, `items`, `enum`, `const`, `pattern`, length and item counts, inclusive numeric bounds, `uniqueItems`, `oneOf`, `not`, `date`, and signed `long`. Unsupported assertions and formats fail with a schema diagnostic, including unsupported rules in unused definitions. Examples outside this subset are `allOf`, `anyOf`, `if`, tuple-style `items`, and nested `$id`. Annotations, including `default`, do not modify the instance.

Diagnostics distinguish instance errors from schema errors and limits. They carry an instance JSON Pointer and a schema resource ID with its own pointer. The WinGet property policy flags unknown properties and casing mismatches. The default policy follows `additionalProperties` with exact property names. Regex matching uses the .NET ECMAScript option without implicit case folding, and string lengths count Unicode scalar values. JSON numbers are compared without floating-point rounding. The standalone engine limits reference and value depth, work, diagnostic count, numeric token size, and regex execution time. Callers still control the byte limits and duplicate-key rejection when parsing their JSON.

The schema API is independent of the CLI preflight and authored-model commands. Run its tests against the canonical source files:

```powershell
$schemas = 'Modules/Dumplings.Plugins/Plugins/WinGet.Manifest/Assets/Schemas/WinGetManifest'
dotnet run --project Toolkits/manifest/schema-tests -c Release -- $schemas
```

For the PowerShell differential, run `schema-tests/Invoke-SchemaOracle.ps1 -OutputPath <file>` and pass that file as the second argument to the same test command.

## Staged Differential Replay

This optional checkout test requires PowerShell 7.4 or later and the locally provisioned `powershell-yaml` version pinned in `PowerShellModules.psd1`. It stages `WinGet.Manifest` in a temporary directory. The SDK does not depend on the stage or on PowerShell. After building the CLI, run from the repository root:

```powershell
pwsh -NoProfile -NonInteractive -File Conformance/manifest-sdk/Invoke-StagedDifferential.ps1 -CliPath Toolkits/manifest/Dumplings.ManifestSdk.Cli/bin/Release/net10.0/Dumplings.ManifestSdk.Cli.dll
```

The replay writes ten physical YAML sets based on the valid JSON fixture. It calls the staged validator on each directory and submits the staged parser's typed documents to the SDK. It checks the consistency diagnostic classifications and their counts against explicit expectations on both sides. It compares named fields for identity and required-field errors, and roles for missing and duplicate documents. It does not require the same file attribution or diagnostic order. A schema-only case must fail staged schema validation and pass SDK consistency checking.

The comparison covers common behavior for parsed multi-file sets. It does not compare YAML parsing, schema revisions, type coercion or spelling normalization, which document anchors a mismatch, or how either validator handles multiple interacting errors.

To compare authored model reads and compaction, capture the PowerShell oracle and pass its output directory as the third argument to the authored-model fixture runner. On Windows, `-Native` also validates the static input and emitted YAML under the shared WinGet CLI lock. The SDK itself emits JSON documents; the oracle renders them as YAML for this check.

```powershell
$cli = 'Toolkits/manifest/Dumplings.ManifestSdk.Cli/bin/Release/net10.0/Dumplings.ManifestSdk.Cli.dll'
$output = 'Sandbox/Evidence/manifest-sdk-compaction-replay'
pwsh -NoProfile -File Toolkits/manifest/tests/Invoke-AuthoredModelOracle.ps1 -OutputDirectory $output -CompactionCli $cli -Native
dotnet run --project Toolkits/manifest/tests -c Release -- $cli Toolkits/manifest/tests $output
```

Pass `-ManifestVersion 1.12.0` to capture the same fixtures at that historical revision. Without an explicit revision, the oracle uses the configured authoring version. The fixture runner reads the selected revision from the oracle catalog and adapts only its checked-in goldens. It compares the recorded oracle observations without modifying them. Version-specific cases cover root defaults, entry-only fields and singleton fields, including the 1.28-only `DesiredStateConfiguration`. Other authored-model revisions remain unqualified even when the independent schema API can validate them.
