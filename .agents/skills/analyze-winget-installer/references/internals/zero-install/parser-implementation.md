# Zero Install parser implementation

See the [family overview](overview.md) for supported formats and source references.

## Parsing behavior

### Detection

Strong detection requires a valid managed PE and a source-backed Zero Install bootstrapper type. Current media must expose exactly one supported configuration resource. The historical generic route uses its CLR type identity and compatible runtime version without a configuration resource. Resource-name strings alone remain weak hints.

`Test-ZeroInstallInstaller` reads PE, CLR identity, and embedded configuration structure only. It ignores adjacent sidecars, feed text, and content directories so package layout cannot change family classification.

### Parse pipeline

1. Resolve and open the managed PE once.
2. Enumerate CLR types and ManifestResource entries through bounded PE metadata.
3. Select one format-catalog configuration profile.
4. Apply adjacent INI or historical appSettings precedence for full analysis.
5. Normalize app URI, mode, arguments, integration selection, and version-gated features.
6. Parse caller-supplied feed XML once when present.
7. Project ARP, switches, scopes, capabilities, content entries, diagnostics, and unresolved fields.

`Get-ZeroInstallInfo -FeedContent` accepts caller-supplied XML and never retrieves the feed. `-ContentDirectoryPath` supplies an explicit local content root. The descriptor selects the format and runtime feature gates; neither parameter makes the parser a solver, signature verifier, or network client.

### Extraction APIs

`Expand-ZeroInstallInstaller` exports embedded configuration, splash, and content resources. Optional raw implementation-archive expansion is inspection only and emits an integrity diagnostic.

`Expand-ZeroInstallImplementation` requires one caller-selected implementation plus local retrieval artifacts and copy-from roots. It applies archive, file, rename, remove, and copy-from records in order inside a temporary staging tree. It computes and verifies the normalized manifest digest before copying selected files to the destination. For legacy `sha1=`, it records source directory timestamps during archive extraction and restores them after every recipe operation because writing children changes parent timestamps. `-SkipManifestDigestCheck` is explicit unsafe research behavior and must not be used as package identity evidence.

The implementation API selects `ImplementationId` and, when needed, `RetrievalMethodIndex` from normalized `FeedInfo`; retrieval inputs arrive through `RetrievalSource` and `SourceImplementation`. Its defaults are 65,536 entries and 2 GiB expanded output. The separate bootstrapper extractor defaults to 1 GiB and exports packaged resources/content. Its optional `-ExpandImplementationArchives` is raw inspection and does not replace digest-verified recipe execution.

## Limits and gaps

### Feed safety

The XML reader prohibits DTDs and external resolution. It validates namespaces, safe identifiers, bounded numbers, URI bases, rollout rules, version ranges, and recipe step names. Unknown operations remain explicit and block complete recipe execution.

### Diagnostics

Profile/version disagreement affects detection and installability. Missing feed content affects target metadata fields. URI mismatch is metadata and security evidence. Interactive integration selection affects protocols and extensions. ARP feature boundaries affect ProductCode and Apps & Features fields. Raw content archives affect payload integrity. These diagnostics remain scenario-neutral until the caller resolves them.

## Performance considerations

### Performance and bounds

The PE is opened once, CLR metadata is enumerated once, and only selected resource ranges are read. Feed XML is parsed once. Content-directory enumeration is non-recursive and bounded. Archive extraction is streaming where the provider allows it. Implementation digest generation walks the staged tree once with bounded entries and bytes. No solver, network request, child process, or external extractor is invoked.

## Representative fixtures

### Coverage

#### Supported capabilities

| Capability | Current support |
| --- | --- |
| managed bootstrapper detection | historical CLR identity and all catalogued configuration resources |
| configuration precedence | embedded fixed lines, historical appSettings, embedded INI, adjacent basename INI |
| runtime feature gates | version-backed silent, scope, store, integration, ARP, and option boundaries |
| feed metadata | localized package text, implementations, package implementations, groups, entry points, commands, dependencies, bindings, restrictions, and references |
| version conditions | exact, exclusion, bounded/open ranges, unions, and inherited conditions |
| capabilities | Windows URL protocols and file types with deterministic integration selection |
| bootstrap content | embedded and explicit top-level content-directory records |
| offline implementation | archive, file, rename, remove, copy-from, normalized manifest generation, and digest verification |
| ARP | versioned display name, publisher, modify path, scope, commands, and escaped URI identity |
| solver, trust, and network | deliberately not implemented |

#### Persistent fixtures

The suite covers the authentic source-built 2.11.5 bootstrapper, official generic releases 2.16.0, 2.21.0, 2.22.0, 2.23.0, 2.23.1, 2.23.3, 2.24.0, 2.24.6, 2.24.8, 2.25.3, 2.25.12, and 2.29.0, plus the current `DeepL.DeepL` application bootstrapper. The stock `0install.exe` and `0install-win.exe` runtime executables are not application bootstrapper fixtures and must not be accepted merely because they share product branding.

Synthetic feeds cover inheritance, localized metadata, `xml:base`, runtime-version conditions, entry points, package implementations, dependencies, commands, runners, capabilities, recipes, unknown steps, manifest digests, malformed values, archive extraction, copy-from, and verify-before-publish behavior.

#### Known boundaries

| Boundary | Current handling | Evidence needed to extend it |
| --- | --- | --- |
| solver selection | expose all normalized inputs and limited runtime applicability | independently implement complete policy only if a concrete authoring workflow requires it |
| feed signatures and trust | preserve key and feed evidence | trusted runtime or independently reviewed cryptographic implementation |
| distribution packages | expose package implementation records | provider-specific installed-state resolver |
| dynamic feed imports | retain references and applicability | caller supplies resolved signed documents |
| network retrieval | return URIs and expected sizes | caller acquires trusted artifacts outside parser |
| runtime absolute paths | return argument arrays and relative executable identity | deployed runtime state |
| archive links | reject before publication | link-aware provider with manifest-preserving Windows semantics |
| unsupported archive types | explicit unsupported operation | source-backed managed provider plus distinct fixture |
| first-run target effects | outside bootstrapper projection | after-first-run VM snapshot |
| legacy `sha1=` implementation manifest | verify with source-backed directory timestamps and interleaved path ordering | official historical implementation archive or malformed timestamp evidence |

The solver, trust store, and network client are independent systems; they are not missing bootstrapper fields. Adding them to the parser would increase risk without improving ordinary WinGet manifest authoring.
