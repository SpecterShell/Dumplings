# DeployMaster parser implementation

See the [family overview](overview.md) for supported formats and source references.

## Parsing behavior

### Detection

Locator inspection requires bounded values at `0x80`, a matching control-range CRC, a valid logical-file or certificate ending, and exactly one normalized control-header profile with complete runtime tuples. The public inspector also requires the locator to point to the PE overlay and corroborates DeployMaster identity through the PE product name or version comments. The classic route uses PE identity, a `BZh9` overlay, a bounded BZip2 member expanding to a PE, the all-ones boundary, valid leading zlib metadata, and a filename catalog bound to the contiguous payload tail.

Marker strings, compression signatures, PE product strings, or one decodable record are insufficient. Detection fails closed when multiple profiles validate or a structural relationship is incomplete.

### Structural dispatch

`DeployMasterFormatCatalog.psd1` stores data-only profile facts: header size, shift, file-table kind, registry route, association route, platform fields, uninstall-command route, observed release range, and evidence. Parser dispatch follows validated byte relationships. The outer PE version is never used as a route selector.

The classic catalog is separate because its compression, identity encoding, record framing, file table, install tree, and ARP semantics differ. Shared low-level binary, archive, PE, checksum, path, and collision helpers are reused without hiding family-specific rules.

Parser routing is based on mutually validating structures. The application author controls the PE product version strings, so they are not an engine-version discriminator.

```text
candidate PE
+-- valid locator at 0x80
|   +-- bounded package and CRC32
|   `-- exactly one normalized Header66/Header70/Header74 profile -> locator route
`-- no locator
    +-- DeployMaster runtime identity
    +-- PE overlay begins BZh9
    +-- bounded runtime member and contiguous zlib catalog
    `-- exact physical or pre-certificate ending -> ClassicBZip2 route
```

A locator profile is accepted only when its scope byte is in range, at least one runtime-core tuple is complete, every core is inside the CRC-protected region, the language block follows the final core, and exactly one catalog profile satisfies those relationships. The classic route binds runtime identity, compression boundaries, the filename record, catalog columns, and the trailing payload chain. A marker or a successful decompression alone is insufficient.

### Extraction

`Expand-DeployMasterInstaller` expands runtime cores, metadata blocks, and package files to distinct safe namespaces. Omitting `Name` selects all entries. Public collision handling prompts only when a collision occurs. Internal inspection uses `Rename`.

Each output path is resolved beneath the destination before writing. The exporter returns a `FileInfo` per written item and defaults to a shared 16 GiB expanded-output budget. It attempts to remove the failing file on copy, decompression, size, or catalog CRC mismatch, without rolling back earlier files. Signed certificate data is never exported as package content.

### Optional runtime inspection

Some command support exists only in compressed runtime code. The parser expands one bounded preferred runtime core and searches its UTF-16 string table for exact slash-prefixed tokens. This establishes feature presence for `/noadmin` and conditionally `/portable`. It does not promote internal relaunch markers into public switches.

## Limits and gaps

### Diagnostics

Raw results contain context-neutral structured `Diagnostics` and machine-readable `UnresolvedFields`. Classic partial behavior, opaque support-DLL effects, incomplete runtime-switch inspection, malformed optional metadata, dual-scope selection, time limitation, unresolved association targets, and portable-only ARP suppression each have stable diagnostic identities.

Structural corruption throws from strict parser entry points. Optional metadata failure preserves already validated identity and file evidence where the ownership boundary permits it. Workflow callers resolve severity for detection, full analysis, authoring, update, or extraction.

### Bounds and invariants

The locator reader caps the CRC-covered range at 1 GiB. The default core-size bound for header validation is 1 GiB, while the optional switch probe caps its preferred core at 128 MiB and the classic BZip2 detector caps runtime output at 64 MiB. Locator file-table validation bounds the metadata buffer at 32 MiB and the table at 4,096 entries. Other readers bound recursion, text, indexed references, and output paths separately.

Classic scanning limits all-ones boundary candidates and zlib records before decompression. Auxiliary records require unique size and CRC matches. Ordinary payload offsets must equal the recovered chain, and behavior records must consume their bounded input exactly before they can project system effects.

### Validation and trust boundaries

The locator CRC checks only the declared integrity range. Extraction bounds each physical range and enforces the declared expanded size and CRC32 where the entry supplies those fields. Some classic records and auxiliary ranges do not have all catalog columns. Recognizing a PE certificate envelope does not verify its signature or replace payload checks.

Metadata projection follows the runtime's ownership boundaries. The built-in identity and explicit registry records can establish ARP values. A support DLL, nested prerequisite, or completion executable can change installed state after the static records run, so its effects remain separate evidence. Conditional dual-scope records are not collapsed to the analyst's current user or elevation state.

The parser opens one installer stream per top-level operation, uses bounded substreams for compressed members, limits recursion and counts before allocation, and checks every file reference against the catalog. Destination paths are normalized without permitting traversal outside the extraction root. Malformed input fails at the structure that owns the invalid range without falling back to a weaker family detector.

### Known gaps

| Gap | Current handling | Evidence needed to close it |
| --- | --- | --- |
| DeployMaster 3.x through 5.x | No verified profile for those releases. Only known structural layouts are accepted | Durable installers or controlled builder media from those generations |
| Classic prerequisite and completion records | Preserve the surrounding bounded records without projecting effects | Paired 2.5.x projects and live or decompiled behavior |
| Classic 2.5.4 and 2.5.5 installed state | Reuse only structurally common fields and retain the 2.5.3 live-evidence limitation | Checkpointed installations of both later classic fixtures |
| Locator prerequisite descriptor positions and condition semantics | Preserve observed fields and report opaque effects | Single-option builder diffs and runtime-path confirmation |
| Support DLL effects | Report the DLL and require separate static or VM analysis | Analysis of the package-specific exported callbacks |
| Project icon reference | Leave `DisplayIcon` unresolved | Builder diff plus runtime resolution of the selected icon payload |
| Expiration source mode | Return the compiled date and message only | Not recoverable from known media because both authoring modes converge |
| `EstimatedSize`, `InstallDate`, source `Stub`, and indexed `DeployN.log` names | Mark runtime-generated | Installed-state evidence for the concrete run |
| Future structural layouts | Reject | A new catalog route backed by bounded fixtures |

## Performance considerations

### One-pass ownership

`Get-DeployMasterInfo` uses one shared package stream for the main structural read, including optional runtime-switch inspection through a bounded core range. PE version-resource lookup is separate. The parser closes the package stream before composing detached ARP, association, execution, and diagnostic results.

Random-access helpers preserve caller-owned stream positions where their contracts require it. The package stream is disposed before final result composition. The locator filename-table search checks candidate headers directly in the existing metadata buffer, at offsets within 1 MiB before the catalog. Only ranges ending within the allowed gap are decoded through the stream. The closest valid block wins, with equal-distance ambiguity rejected. See [the paired measurements](../../parser-development/performance-results.md#deploymaster-candidate-scanning) for the allocation result and its working-set caveat.

## Implementation mapping

- `Modules/Dumplings.Plugins/Plugins/Installer.DeployMaster/Plugin.psd1` registers the public module. `Installer.DeployMaster.psd1` selects the native probe, inspect, and expand functions.

### Implementation map

- `DeployMaster.psm1` owns public APIs, ARP/result composition, and extraction orchestration. `DeployMasterModern.psm1` owns catalog validation, structural route selection, modern control/data records, and shared destination/association decoding. `DeployMasterClassic.psm1` handles classic runtime, catalogs, and item streams using the shared family decoding where the layouts agree. All three live under `Modules/Dumplings.Plugins/Plugins/Installer.DeployMaster/Libraries/Installers`. Implementation modules are imported locally.
- `Modules/Dumplings.Plugins/Plugins/Installer.DeployMaster/Libraries/Installers/DeployMasterFormatCatalog.psd1` contains the verified route profiles.
- `Modules/Dumplings.Plugins/Plugins/WinGet.Analysis/Libraries/Infrastructure/InstallerAnalyzer.psm1` performs provider-neutral candidate routing.
- `Modules/Dumplings.Plugins/Plugins/WinGet.Analysis/Libraries/WinGet/WinGetAnalysis.psm1` composes schema-valid WinGet suggestions from exact parser evidence.
- `Modules/Dumplings.Plugins/Tests/Installers/DeployMaster.Tests.ps1` covers classic, archived locator, controlled builder, malformed, extraction, scope, architecture, ARP, and policy behavior.

## Representative fixtures

- Archived 2.5.3, 2.5.4, and 2.5.5 media establish the `ClassicBZip2` runtime, zlib catalog, component forests, and classic registry/association grammars.
- Archived 6.0.1 and 6.1.2 media establish `Header66`, the legacy delimited registry route, form-feed associations, and no `/userall` support.
- Archived 6.5.1, 6.5.2, 6.5.3, and 7.1.1 media establish `Header70` and the fixed unquoted-executable/quoted-log uninstall command.
- Archived 7.2.0 and 7.6.0 media plus controlled 7.7 output establish `Header74`, package settings, conditional path quoting, current associations, portable choices, scope variants, and x86/x64 payload selection.
- Controlled VM installations cover machine, user, user-with-administration, dual-scope, mixed architecture, portable-only, and custom visible/hidden ARP records.

### Coverage

#### Supported capabilities

| Capability | Classic 2.5 | Header66 | Header70 | Header74 |
| --- | --- | --- | --- | --- |
| Structural detection | Yes | Yes | Yes | Yes |
| Runtime extraction | BZip2 | raw LZMA | raw LZMA | raw LZMA |
| Identity and destinations | Yes | Yes | Yes | Yes |
| Complete payload catalog and extraction | Yes | Yes | Yes | Yes |
| Components and destination trees | Yes | Yes | Yes | Yes |
| Registry writes | string and DWORD route | legacy delimited route | opcode route | opcode route |
| File associations | classic form-feed route | form-feed route | form-feed route | form-feed or current UTF-8 route |
| Prerequisites and completion | unresolved | Yes | Yes | Yes |
| Architecture-selected payloads | x86 observed | Yes | Yes | Yes |
| Built-in ARP | 2.5.3 live-proven | live-proven | live-proven | live-proven |
| Custom visible and hidden ARP | literal writes | literal writes | literal writes | controlled and live-proven |
| Silent installation | interactive-only | `/silent` | `/silent` | `/silent` |
| Portable settings | absent | absent | absent | Yes when compiled |
| Windows 10 ranges | absent | absent | Yes | Yes |
| Windows 11 ranges | absent | absent | absent | Yes |

"Yes" means implemented with a stable structural or controlled fixture. Conditional support-DLL, child-installer, launch-context, and runtime-generated effects remain separate evidence.

#### Persistent and research fixtures

| Fixture family | Route | Purpose |
| --- | --- | --- |
| archived 2.5.3 media | `ClassicBZip2` | complete classic extraction, component forests, files, shortcuts, URL shortcuts, registry, associations, interactive-only runtime, and live ARP |
| archived 2.5.4 and 2.5.5 observations | `ClassicBZip2` | common runtime, identity, catalog, payload, and uninstaller structure; installed state not yet validated |
| archived 6.0.1 and 6.1.2 | `Header66` | 66-byte header, legacy registry route, form-feed associations, old relaunch and uninstall quoting |
| archived 6.5.1, 6.5.2, 6.5.3, and 7.1.1 | `Header70` | Windows 10 bounds, opcode registry, `/userall`, `/noadmin`, and fixed uninstall quoting |
| archived 7.2.0 and 7.6.0 | `Header74` | Windows 11 bounds, package settings, current catalog, and conditional path quoting |
| controlled 7.7 matrix | `Header74` | scope, marker 6, mixed architecture, file policies, associations, portable choices, URLs, custom ARP, prerequisites, expiration, and update policy |
| Brinno Video Player | locator-based production media | legacy production catalog and explicit x86 HKLM EXE ARP behavior |

The durable fixture cache is external to the repository. Generated, expanded, decompiled, and VM state belongs under ignored research storage and is not a committed parser dependency.

#### Live installed-state evidence

Controlled VM validation covers locator releases 6.1.2, 6.5.2, 6.5.3, 7.1.1, and 7.2.0 plus current machine, user, elevated-user, dual-scope, mixed-architecture, portable-only, and custom ARP variants. It establishes registry hives and views, full locator ARP values, URL fallback, version splitting, uninstall quoting, generated uninstaller names, deployment-log tracking, and machine-scope silent no-op behavior.

Only classic 2.5.3 has live installed-state evidence. Its shared `%WINDOWS%\UnDeploy.exe` route, small ARP value set, display-name construction, 32-bit HKLM view, and DeployIT log value are not extrapolated beyond structurally common fields for 2.5.4 and 2.5.5.

#### Known gaps

| Gap | Current handling | Evidence needed |
| --- | --- | --- |
| DeployMaster 3.x through 5.x | unverified, with no version-based fallback | durable installer or controlled builder media from those releases |
| Classic prerequisites and completion | retain bounded records and emit partial-effects diagnostic | paired 2.5.x projects or runtime decompilation plus installed-state comparison |
| Classic 2.5.4 and 2.5.5 installed state | project only structurally common evidence | checkpointed installation and uninstall comparison |
| Locator custom prerequisite fields and condition semantics | preserve descriptors and opaque fields | single-option builder differentials and runtime branch confirmation |
| Support DLL effects | report DLL, architecture, and manual-validation diagnostic | static analysis of the exact exports or VM validation |
| Optional locator `DisplayIcon` value | omit final path while retaining the ARP limitation | builder differential plus runtime resolution of the selected icon source |
| Expiration authoring mode | report compiled final date and message | not recoverable from known shipped media because source modes converge |
| `EstimatedSize`, `InstallDate`, source `Stub`, and indexed `DeployN.log` | identify as runtime-generated | concrete installed-state capture |
| Future layouts | reject | bounded fixture and a new data-driven route |

#### Regression requirements

A framing change needs malformed synthetic coverage and at least one distinct archived generation. Scope, ProductCode, ARP values, silent behavior, generated command lines, and portable suppression require VM evidence when they depend on launch state. A new runtime token must be tied to reachable behavior before it becomes a public switch.
