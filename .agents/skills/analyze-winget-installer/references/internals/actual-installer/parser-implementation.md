# Actual Installer parser implementation

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Stream and object ownership

The parser opens streams in the smallest helper that owns them and disposes them in `finally`. Embedded ZIP and explicit companion contexts remain open only across one batched selection or one top-level analysis pass. Public payload catalogs remove native archive entries and live container handles. Temporary files exist only for cabinet APIs requiring filesystem paths and selective PE analysis.

## Parsing behavior

### Detection route

Detection is strict and content-first.

1. Resolve the filesystem path before managed code opens it.
2. Require a valid PE layout.
3. Search from the PE overlay for bounded CAB candidates. If none contain a setup configuration entry, enumerate complete embedded ZIP ranges instead.
4. Require exactly one matching `setup.ini` or `aisetup.ini` entry across the accepted containers.
5. Match container kind, metadata name, and metadata position to one catalog route.
6. Decode the bounded configuration.
7. Require a `[Setup]` section with nonempty `AppName`.
8. Require at least one supported numeric `[Files]` row or a nonempty `DataFileName`. The metadata-only ZIP route always requires `DataFileName`.
9. Build the physical/logical payload map under count and range limits.

`Test-ActualInstaller` returns false on any failed invariant. `Get-ActualInstallerInfo` and extraction operations throw because a caller explicitly selected this family.

PE version resources and marker strings do not satisfy detection. They can remain weak analyzer hints, but the parser must reject an ordinary PE containing `aisetup.ini` as text.

### Route dispatch

The format catalog maps physical evidence to `Cabinet3`, `Cabinet4`, `Cabinet5`, `Zip6Plus`, or `ZipExternalData`. The configured builder major version is checked only after selection. A mismatch emits `ActualInstaller.Format.VersionRouteMismatch`. The parser keeps the structural route because applying a version-selected decoder could reinterpret unrelated bytes.

This design makes future extension explicit. A new metadata position, archive type, or payload identity requires a new route record and fixtures. A new INI key within an existing physical route usually belongs to metadata interpretation instead.

### Cabinet discovery

Cabinet discovery searches for `MSCF` after the PE overlay boundary with a fixed maximum candidate count. For each candidate it validates the 36-byte header, version, complete length, CFFILE table offset, file count, each 16-byte record, filename terminator, and decoded nonempty filename. `AcceptedEnd` prevents an `MSCF` byte sequence inside a validated cabinet from becoming another top-level archive.

The parser reads only catalog metadata at discovery time. It materializes one exact cabinet range into a temporary file only when the shared cabinet decoder needs a path for metadata or selected payload extraction. Temporary roots are removed in `finally`.

### ZIP discovery

ZIP discovery delegates exact range derivation to `Get-EmbeddedZipArchiveRange` and opens each range through shared archive infrastructure. It enumerates central-directory entries, rejects empty or excessive archives, and closes every context in `finally`. A malformed candidate is skipped during discovery. Once a route is selected, disappearance or corruption of a previously validated selected entry is an error.

### Configuration parsing

The parser enforces a 4 MiB configuration limit. ZIP metadata is read directly into a bounded byte array. Cabinet metadata is selected into a temporary file. Both paths use the same INI semantics: encoding detection, merged repeated sections, last duplicate key, and comment exclusion.

`Get-DictionaryValue` from `Data.Object` provides explicit key precedence. New aliases should be added only when observed media proves they have the same meaning. A missing key is different from a present empty key.

### Information projection

`Get-ActualInstallerInfo` composes the common parser contract from the layout and decoded tables. It returns:

- Common identity, ARP, scope, path, and diagnostic properties.
- Structural route and builder-version evidence.
- The parsed configuration, embedded `PayloadCatalog`, optional `CompanionPayloadCatalog`, and combined `InstalledPayloadCatalog`, all stripped of live archive objects.
- Bounded container summaries.
- Registry operations, statically projectable registry writes, custom ARP groups, protocols, typed file extensions and shortcuts, bounded command conditions, command applicability, and variables.
- Compiled setup policy, requirements, media sources, documented setup switches, and the complete documented exit-code evidence map.
- Selective architecture and dependency evidence from the configured main executable and bounded adjacent sidecars.

The parser keeps raw facts provider-neutral. WinGet-specific default suppression and manifest suggestions belong in `Get-WinGetInstallerAnalysis` outside the raw family result.

### Extraction route

Normal extraction filters available payload records by the optional wildcard `Name`. Omission means all available installed files. Each destination goes through the shared safe target resolver and reserves its case-insensitive output identity before writing.

Selections are grouped by physical container. A ZIP range is opened and enumerated once before all exact source-name selections are exported. A cabinet range is materialized once and passed to one cabinet selection operation. Aggregate expanded bytes are checked before writing, and destination order remains the logical selection order.

`CollisionAction` supports `Prompt`, `Error`, `Skip`, `Overwrite`, and `Rename`. `Prompt` asks only after an actual collision. Internal parser callers use `Rename` to avoid interaction.

Raw mode copies validated physical ranges under `_actual`. It applies the same wildcard, collision, and output bounds but does not decompress their contents.

Metadata-entry mode selects entries from the metadata container and writes them under `_actual\metadata`. Setup EXE + Data takes an explicit local `CompanionFile`. The parser checks the leaf name when `DataFileName` is literal and the length when `DataFileSize` is a positive integer. It requires a 7z archive, rejects links, encryption, duplicates, and unsafe paths, and maps the source tree below the extraction root. Neither command looks for or downloads a companion.

Normal extraction requires the companion whenever the compiled setup declares one, even if the selected name matches an embedded file. The extractor can write embedded files before discovering a missing or invalid companion. It returns the exported `FileInfo` objects on success and does not roll back previously written outputs on failure. `-RawEntries` and `-MetadataEntries` are mutually exclusive and neither accepts `-CompanionFile`.

`CommandApplicability` projects published gates: timing, Launch-on-OS selection, `-nocmdifsilent`, and `-nocmdifupdate`. A bounded evaluator resolves simple `IF` comparisons when both operands are literals or deterministic installer variables. It leaves runtime operands, unsupported grammar, and `IFMSG` as unknown and never reads host state. `ExternalArchivePlans` recognizes documented `ZIP:` commands and the observed download-plus-7za sequence while leaving execution and network retrieval to the runtime.

Generated outputs are route capabilities. Cabinet5 and numbered-ZIP generated uninstallers use `ExactCopy` because installed 5.2, 8.0, and 8.4 binaries matched their metadata helpers byte for byte. Extraction writes those helpers to the configured uninstaller destination. No equivalent claim is made for generated updater helpers or older routes.

If no selected file survives availability and wildcard filtering, extraction throws so it never reports an empty successful operation.

### Extension checklist

Before adding support for another generation:

1. Cache a durable artifact and record its hash and provenance outside the repository.
2. Prove the exact container sequence and metadata entry.
3. Compare configuration grammar with existing routes.
4. Add a catalog route only for a physical change.
5. Add synthetic malformed-range coverage and a real fixture assertion.
6. Validate metadata and ARP against a checkpointed VM when static semantics affect package matching.
7. Keep unresolved dynamic behavior diagnostic without inventing a fallback.

## Limits and gaps

### Diagnostics

Raw parser diagnostics are context-neutral. Current family diagnostics include:

| ID | Meaning |
| --- | --- |
| `ActualInstaller.Metadata.DynamicVersion` | `AppVersion` is an unresolved build/runtime expression |
| `ActualInstaller.Format.VersionRouteMismatch` | Builder-version evidence conflicts with the validated physical route |
| `ActualInstaller.ARP.LegacyKeyUnresolved` | Visible ARP intent exists but the supported legacy configuration does not expose key identity |
| `ActualInstaller.ARP.MultipleCustomEntries` | More than one complete custom uninstall key prevents selection of one ProductCode |
| `ActualInstaller.Architecture.UnknownConfiguration` | An explicit architecture enum is not source-backed and remains unresolved |
| `ActualInstaller.Configuration.EncodedCommandsDecoded` | Guarded XOR-2 decoding recovered recognized command fields |
| `ActualInstaller.Registry.RuntimeExpression` | Registry operations with runtime-only keys or values were retained but excluded from static projection |
| `ActualInstaller.Commands.RuntimeCondition` | Command conditions require runtime or interactive evidence |
| `ActualInstaller.Installability.SilentDisabled` | Compiled setup policy rejects `/S` |
| `ActualInstaller.Extraction.CompanionDataRequired` | The setup expects a caller-supplied 7z data file |
| `ActualInstaller.Extraction.CompanionDataAnalyzed` | A caller-supplied companion archive contributed bounded payload evidence |
| `ActualInstaller.Extraction.RuntimeDownload` | Runtime commands or variables fetch payload data that static parsing will not download |
| `ActualInstaller.Extraction.GeneratedHelperExactCopy` | A generated uninstaller can be reconstructed as a verified exact helper copy |
| `ActualInstaller.Extraction.GeneratedTemplateOutput` | A helper exists, but final bytes are not established for that output kind or route |
| `ActualInstaller.Extraction.MissingPayload` | A logical row has neither a direct payload nor a unique helper template |
| `ActualInstaller.Payload.MainExecutableUnresolved` | The configured main executable cannot be selected uniquely from installed payloads |
| `ActualInstaller.Payload.AnalysisLimit` | The bounded architecture/dependency sidecar selection exceeded its analysis limit |
| `ActualInstaller.Payload.ArchitectureAnalysisFailed` | PE architecture analysis failed for a selected payload file |
| `ActualInstaller.Payload.DependencyAnalysisFailed` | dependency analysis failed for a selected payload file |

Registry association helpers can add their own structured diagnostics. Scenario policy is applied later by full analysis, manifest authoring, manifest update, or extraction workflows.

### Bounds

| Resource | Current bound or rule |
| --- | --- |
| Configuration | 4 MiB |
| CAB candidates | 4096 |
| Logical/archive entries | 65536 |
| Embedded ZIP archives | 64 during discovery |
| CAB filename | 4096 bytes before NUL required |
| Extraction output | 16 GiB default aggregate, caller-reducible |
| Selective payload analysis | 32 files and 64 MiB aggregate |
| Companion catalog | 65536 entries and 16 GiB declared output by default |
| Paths | Shared traversal, root, reserved-name, and duplicate checks |

The shared archive and cabinet layers can impose stricter secondary bounds. Family limits do not weaken them.

## Performance considerations

### One-pass analysis context

Every top-level information or extraction operation builds one logical layout.

```text
Get-ActualInstallerLayout
+-- resolve source path
+-- validate PE and obtain overlay boundary
+-- discover bounded CAB sequence; use ZIP ranges if no CAB names the configuration
+-- locate exactly one metadata configuration
+-- select physical route
+-- decode configuration once
+-- parse [Files] once
`-- join logical records to physical payload entries
```

The resulting context contains resolved path, file length, PE layout, overlay offset, selected route, ordered containers, metadata container and entry, parsed configuration, file records, and payload catalog. Callers reuse it so they do not reopen and reparse every layer for each metadata field.

### Performance rules

- Do not read the complete setup into a byte array.
- Search only the overlay region for CAB signatures.
- Parse the configuration and file table once per top-level operation.
- Open each selected ZIP range once per operation, regardless of selected entry count.
- Materialize each selected CAB once per operation.
- Keep large payload bytes out of PowerShell object arrays.
- Return serializable evidence (omit archive objects or open streams).

The diagnostic benchmark harness accepts `-ActualInstallerPath` and optional `-ActualInstallerCompanionFile`. On PowerShell 7.6.5, the 11.9 MB fixed 9.6 fixture completed warm parser analysis in about 1.15 seconds with 109 MB allocated and full extraction in about 0.99 seconds with 104 MB allocated. The controlled 9.6 hybrid plus companion completed analysis in about 0.93 seconds and extraction in about 0.75 seconds. Peak working set was about 311-320 MB in the historical process that loaded the former monolithic module. Measure startup again with the current selected plugin owners before using those figures to estimate worker memory.

## Implementation mapping

### Module boundaries

`Modules/Dumplings.Plugins/Plugins/Installer.ActualInstaller/Plugin.psd1` loads `Libraries/Installers/ActualInstaller.psm1`, beside the physical route catalog `ActualInstallerFormatCatalog.psd1`. Generic PE, binary search, bounded-range copying, ZIP handling, cabinet extraction, path safety, collision behavior, INI decoding, registry association projection, and structured diagnostics remain in shared infrastructure.

The family parser owns only Actual Installer semantics: which container is metadata, how physical entries map to `[Files]`, which setup keys represent identity and scope, and when built-in ARP evidence is valid.

## Representative fixtures

### Coverage

#### Supported capabilities

| Capability | Cabinet3 | Cabinet4 | Cabinet5 | Zip6Plus | ZipExternalData |
| --- | --- | --- | --- | --- | --- |
| Structural detection | Yes | Yes | Yes | Yes | Yes when metadata-only media declares `DataFileName` |
| Metadata extraction | Yes | Yes | Yes | Yes | Yes |
| Installed payload catalog | Yes | Yes | Yes | Yes | Yes when `Get-ActualInstallerInfo -CompanionFile` is used |
| Installed payload extraction | Yes | Yes | Yes | Yes | Yes with explicit `CompanionFile` |
| Raw container export | Yes | Yes | Yes | Yes | Executable metadata container only |
| Metadata/helper entry export | Yes | Yes | Yes | Yes | Yes |
| Literal package identity | Yes | Yes | Yes | Yes | Yes |
| ProductCode | Unresolved | Literal `AppName`, VM validated | Product GUID | Product GUID when configured | Product GUID when configured |
| Scope | Legacy administrator/PE evidence | Legacy administrator/PE evidence | Supported compiled evidence | `InstallLevel` when present | `InstallLevel` when present |
| Dual-scope alternatives | Not verified | Not verified | Not verified | Yes when `InstallLevel` is 2 or 3 | Yes when `InstallLevel` is 2 or 3 |
| Default install location | Yes when deterministic | Yes when deterministic | Yes when deterministic | Yes when deterministic | Yes when deterministic |
| Literal custom registry writes and ARP groups | Parsed where grammar matches | Parsed where grammar matches | Parsed where grammar matches | Parsed where grammar matches | Parsed where grammar matches |
| Dedicated file extensions | Parsed where present | Parsed where present | Parsed where present | Parsed where present | Parsed where present |
| Protocol associations | Literal registry evidence only | Literal registry evidence only | Literal registry evidence only | Literal registry evidence only | Literal registry evidence only |
| Shortcuts and commands | Typed fields where grammar matches | Typed fields where grammar matches | Typed fields where grammar matches | Typed fields plus guarded XOR-2 decoding | Typed fields plus external archive plans |
| Setup policy and requirements | Selected fields | Selected fields | Selected fields | Silent policy, requirements, prerequisites, version bounds, and media sources | Same compiled configuration model |
| Payload PE architecture and dependencies | Selective bounded analysis | Selective bounded analysis | Selective bounded analysis | Selective bounded analysis | Selective bounded analysis when `CompanionFile` is supplied |
| Generated uninstaller reconstruction | No | No | Exact helper copy | Exact helper copy | Exact helper copy when represented by the numbered payload ZIP; otherwise route-dependent |
| Dynamic online values or downloads | Reported, never fetched | Reported, never fetched | Reported, never fetched | Decoded and reported, never fetched | Decoded and reported, never fetched |
| External Setup EXE + Data archive | N/A in verified media | N/A in verified media | N/A in verified media | Compiled filename reported | Bounded 7z/LZMA extraction supported |

"Yes" means the parser has a structural implementation and at least one stable fixture. It does not imply that every option in that generation has been decoded.

#### Persistent real fixtures

The focused Pester suite resolves durable files below the external `Dumplings-TestFixtures` cache.

| Fixture | Route | Regression purpose |
| --- | --- | --- |
| Archived 3.8 `aisetup.exe` capture | `Cabinet3` | metadata-first `setup.ini`, 50 mapped payloads, legacy unresolved ProductCode |
| Archived 4.8 `aisetup.exe` capture | `Cabinet4` | metadata-first `aisetup.ini`, 53 mapped payloads, VM-validated name-key ARP route |
| Archived 5.2 `aisetup.exe` capture | `Cabinet5` | metadata-last CABs, 51 mapped payloads, VM-validated modern ARP tuple |
| Archived 6.6 `aisetup.exe` capture | `Zip6Plus` | first verified decimal-indexed ZIP generation, 42 mapped payloads |
| Archived 6.7 `aisetup.exe` capture | `Zip6Plus` | `SystemType=0` architecture policy and 42 mapped payloads |
| Archived 8.0 `aisetup.exe` capture | `Zip6Plus` | machine-only scope and `.aip` extension evidence |
| Archived 8.2 and 8.4 `aisetup.exe` captures | `Zip6Plus` | guarded XOR-2 command decoding |
| Archived 8.3 `aisetup.exe` capture | `Zip6Plus` | plain command fields on the same physical route |
| Truncated archived 8.2 capture | rejected | valid outer PE with physically incomplete metadata ZIP must not route |
| Fixed 9.6 `aisetup9.6.exe` capture | `Zip6Plus` | literal builder/application version, Product GUID, and 43 mapped payloads |
| Archived Actual Updater 4.8.1 | `Zip6Plus` | 9.2-built updater subtype, encoded commands, and 12 mapped payloads |
| Current `ActualInstallerFree10-online.exe` capture | `Zip6Plus` | 9.8 compiled configuration, dynamic `<V>`, dual-scope default-user policy |
| Actual Updater Free 5.0 | `Zip6Plus` | separate product subtype, literal version and Product GUID, no name hardcoding |
| Controlled 9.6 Setup EXE + Data output | `Zip6Plus` plus companion 7z | embedded generated-uninstaller records and external application payload extraction |
| Controlled 9.8 `SystemType` outputs | `Zip6Plus` | enum values 0, 1, and 2 mapped to 32-bit/default, 64-bit-only, and 32-bit-only layouts |
| Archived `Downloader.exe` | rejected | same-publisher executable without an Actual Installer container sequence |

The test suite also generates a minimal metadata-first cabinet fixture and a numbered-ZIP fixture for malformed-input, extraction, scope, association, collision, and dynamic-version assertions.

#### Additional research corpus

Internet Archive captures are useful for filling chronology gaps, but a URL or capture count is not itself parser coverage. Each unique binary must be hashed, structurally classified, and compared before it is added to the verified matrix.

| Historical URL | Research value |
| --- | --- |
| `http://www.actualinstaller.com/aisetup.exe` | Older root-path builder media from 2006 onward |
| `http://www.actualinstaller.com/download/aisetup.exe` | Main builder chronology with many unique captures |
| `http://www.actualinstaller.com/InstallerGD-3_7_5.exe` | Possible 3.7.5 boundary artifact; captures reported as HTML require content verification |
| `http://www.actualinstaller.com:80/eimsetup.exe` | Separate product or predecessor line; MIME and structure require verification |
| `https://www.actualinstaller.com/download/ActualInstallerFree10-online.exe` | Current online wrapper and dynamic metadata |
| `https://www.actualinstaller.com/download/ActualUpdaterFree5.0.exe` | Actual Updater subtype |
| `https://www.actualinstaller.com/download/aisetup9.6.exe` | Verified fixed-version 9.6 builder media |
| `https://www.actualinstaller.com/download/ausetup.exe` | Verified Actual Updater 4.8.1 media built by 9.2 |
| `https://www.actualinstaller.com/download/Downloader.exe` | Verified negative sibling product without the setup container structure |

HTML captures at an `.exe` URL must be rejected before fixture classification. Deduplicate Wayback captures by cryptographic hash; timestamp and response URL are insufficient.

#### VM-validated evidence

The 4.8, 5.2, 6.6, 8.0, and 9.6 builder setups have installed-state comparisons for machine scope, 32-bit registry view, display metadata, install location, icon, and uninstall command. The 4.8 runtime uses an `AppName` uninstall key and versioned display name; 5.2 and later tested media use Product GUID keys. The 3.8 setup remained in pre-initialization state on the Windows 11 validation VM under both PowerShell Direct and an interactive scheduled task: it created no window, log, files, or ARP state before the bounded timeout. That failed run is installability evidence for the tested environment and does not prove its uninstall-key derivation. Other fixture assertions are primarily static unless their focused test or research record says otherwise.

The documented exit-code table is source-backed runtime behavior. It is not a substitute for recording the concrete installer process exit code during dynamic validation, especially for online, update-only, prerequisite-bearing, or silent-prohibited projects.

#### Known gaps

| Gap | Current handling | Evidence needed to close it |
| --- | --- | --- |
| Actual Installer 1.x, 2.x, and pre-3.8 media | No verified fixtures. Unrecognized structures are rejected; version claims do not veto a structurally accepted route. | Durable unique binaries and exact container maps |
| Exact transition between cabinet routes and early point releases | Use only verified physical route | Additional unique captures near each boundary |
| Cabinet3 uninstall-key derivation | Report visible ARP intent with unresolved ProductCode | Completed 3.x installation and VM registry result |
| Generated updater output | Preserve metadata helper evidence only | Runtime generation algorithm and output verification |
| Full `[Files]` field grammar | Decode legacy fields, compact policy indexes, and split early-ZIP indexes; preserve unknown tails | One-option builder diffs for the remaining route-specific fields |
| Conditional `[Registry]` semantics and split-token target identity | Decode all established fields, retain unresolved operations separately from projectable writes | Controlled conditional records plus token/elevation VM matrix |
| Complete `[Extensions]` grammar | Decode legacy/current layouts, executable, parameters, working directory, icon, and default-selection flag | Controlled association matrix and registry comparison for remaining fields |
| Unverified shortcut tail fields and conditions | Return typed established fields plus complete field arrays | Builder diffs and installed shortcut inspection |
| Command control flow and child side effects | Return typed command records; never execute or inherit switches | Builder diffs, runtime inspection, and child-effect boundary rules |
| Other setup tables and variables | Retain in raw `Configuration` | Stable grammar and runtime evidence |
| Metadata-only Setup EXE + Data corpus fixture | Synthetic metadata-only route is implemented; real 9.6 hybrid media is covered | Builder-produced media that embeds no generated payload records |
| Online downloads and dynamic `<V>` | Decode literal source expressions; never fetch during parser operation | Source-specific higher-level workflow or VM evidence |
| Exact uninstaller command quoting and custom arguments | Return resolved executable path only; leave quiet command null | Cross-generation installed-state comparisons |
| Numeric `SystemType` values outside 0, 1, and 2 | Leave layout and default registry view unresolved | Builder evidence for a new enum member |
| Conditional operation simulation | Evaluate bounded literal `IF` comparisons; preserve runtime operands, `IFMSG`, platform gates, and silent/update suppression as conditional evidence | Additional compound or undocumented comparison forms and VM scenario results |
| Future archive routes | Reject | New structural catalog entry backed by fixtures |

#### False-positive controls

The suite rejects marker-only PE files. Future negative fixtures should include ordinary PE files with CAB resources, generic ZIP SFX files containing `aisetup.ini` text, and archives with a `[Setup]` section but no numeric `[Files]` catalog.

#### Validation expectations

A format change is complete only when synthetic malformed-input coverage and a distinct real artifact agree. ARP, scope, silent behavior, and dynamic registry identity require checkpointed VM comparison when they affect package matching. Research tools may cross-check a format, but no external extractor or builder executable becomes a parser runtime dependency.
