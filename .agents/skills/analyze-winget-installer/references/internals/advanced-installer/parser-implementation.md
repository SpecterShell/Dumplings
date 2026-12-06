# Parser implementation

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Catalog and handlers

`AdvancedInstallerFormatCatalog.psd1` contains immutable profile data. Profiles select footer, catalog, configuration, payload, transform, and bootstrapper-ID routes. Handler maps resolve route IDs to focused readers. Version comparisons do not choose field offsets while records are being parsed.

## Parsing behavior

### Detection route

`Get-AdvancedInstallerFormatInfo -AsProbe` returns `mismatch` when no valid footer is found and `indeterminate` when the footer validates but the catalog route cannot be read. A complete profile returns `match`, possibly with `Unsupported: true` if fallback media has an unknown transform. The probe includes detached outer inspection data for supported profiles. It does not select a nested MSI.

## Limits and gaps

### Bounds

- Embedded and external file counts are each no more than 65,536, and their sum is nonzero.
- The footer lies inside the file and its self-pointer equals its physical offset.
- The embedded catalog ends before the optional external table, and both end exactly at their declared boundaries.
- Catalog start is before its declared end and after payload storage.
- Names are bounded before allocation and decoded with strict encodings.
- Every payload range finishes before the catalog.
- External names resolve beneath the setup directory, and absent sibling files remain warnings without causing false-negative format detection.
- Configuration is limited to 4 MiB.
- Nested 7z extraction validates paths and caps the archive at 200,000 entries. The native allocator uses a 64 MiB metadata budget that rises to 512 MiB for decoding, including retained catalog state and solid-block buffers. These are native allocation limits (distinct from process working-set guarantees).
- Unknown transforms remain opaque.

### Fallback

Unknown structure versions, and explicit builder versions outside their structural profile's range, can use the compatibility profile only after a complete footer and catalog route validates. The result sets `IsFallback` without inferring a release. Explicit version evidence can still be reported. An isolated signature never qualifies.

### Static-analysis boundary

The footer and catalog prove physical payload ranges and selection classes. The INI can prove literal online URLs and architecture flags. MSI tables prove package identity and authored registry behavior. Runtime prerequisites, target-machine conditions, passwords, downloaded packages, and custom actions may still require VM validation.

Partial MSI reads use a validated direct embedded MSI range. A known XOR prefix is exposed through a bounded decoding view. Archive, external, and download selections require other routes. The stream partial reader defaults to 8 MiB each for the outer read budget and the nested MSI reader. It restores the caller's stream position, does not own that stream, and does not claim whole-file verification.

## Performance considerations

### Analysis context

One top-level parse opens the installer once and builds this context:

```text
resolved path
+-- validated footer
+-- exact-consumption payload catalog
+-- exact-consumption external sibling table
+-- decoded configuration entry
+-- GeneralOptions
+-- format profile and version evidence
+-- media classification
`-- MSI payload selection
```

`Get-AdvancedInstallerInfo` projects this context. `Get-AdvancedInstallerFormatInfo` normally projects detached format evidence. The registry's `Inspect` and `Selected-Msi` use the outer inspection object from the probe. Family extraction can accept that object and reuse its catalog. The public facade takes a path and dispatches extraction separately.

`SupportedMediaModes` and `Capabilities` describe what the selected profile range can encode. They do not prove that the current file contains every listed feature. `MediaType`, `MediaInfo`, `MsiPayloadSelection`, and `ArchitectureSelectionEvidence` contain the current-file observations.

### Performance evidence

The 2,167,225,168-byte BenchMate fixture is the large-media regression. A prior local run recorded 13.74 seconds and a 221.8 MiB peak working set for catalog analysis plus selected MSI parsing. That result is not a measurement of the current bridge or decoder. The test checks selected metadata and a 60-second watchdog when the pinned fixture is available. It has no working-set assertion.

## Implementation mapping

### Module boundary

Select `Installer.AdvancedInstaller` and bind its required `installer.msi` capability to the selected `Installer.MSI` instance. The plugin runs parser commands in private runspaces in the host process, and `installer.msi` handles selected-package metadata and cleans up temporary extraction. The staged installer toolkit supports this family through an explicit preset (standalone `-Plugin` selection is unsupported).

`Expand-AdvancedInstaller` returns the destination directory even when only one member is selected. It defaults to the installer's directory. The facade can prompt on collisions, while registry extraction defaults to `Rename` and rejects `Prompt`.

### Implementation files

- `Modules/Dumplings.Plugins/Plugins/Installer.AdvancedInstaller/Libraries/Installers/AdvancedInstallerFormatCatalog.psd1`
- `Modules/Dumplings.Plugins/Plugins/Installer.AdvancedInstaller/Libraries/Installers/AdvancedInstaller.psm1`
- `Modules/Dumplings.Plugins/Plugins/Installer.AdvancedInstaller/Libraries/Installers/AdvancedInstaller.psm1`
- `Modules/Dumplings.Plugins/Plugins/Installer.AdvancedInstaller/Installer.AdvancedInstaller.MsiService.psm1`
- `Modules/Dumplings.Plugins/Plugins/Installer.AdvancedInstaller/Source/Managed/AdvancedInstaller7z/Archive.cs`
- `Modules/Dumplings.Plugins/Plugins/Installer.AdvancedInstaller/Source/Native/AdvancedInstaller7z/AdvancedInstaller7z.c`
- `Modules/Dumplings.Plugins/Plugins/Installer.MSI/Libraries/Installers/MSI.psm1`
- `Modules/Dumplings.Plugins/Plugins/WinGet.Analysis/Libraries/Infrastructure/InstallerAnalyzer.psm1`

## Representative fixtures

### Coverage

#### Implementation parity

| Area | Status | Evidence or remaining work |
| --- | --- | --- |
| Physical footer | Implemented | Source-grounded 74-byte `footer-v1`, self-pointer, per-build RFC 4122 version-4 bootstrapper UUID, signed tails, and bounds. |
| Unicode catalog | Implemented | Exact 20-byte v0 records on a controlled 6.4 build and exact 24-byte v1 records on controlled 8.6 plus TI-Nspire, TeraCopy, FxSound, Devolutions, and BenchMate media. |
| ANSI catalog | Partially validated | Exact 20-byte records and Windows-1252 names are validated against controlled Advanced Installer 6.3 media. The catalog can route structurally compatible 1.4 through 6.2 media, but those release boundaries still require official generated EXE fixtures. |
| Configuration | Implemented | BOM and BOM-less Unicode/ANSI detection with literal INI projection. |
| Direct embedded MSI | Implemented | TI-Nspire and Dragonframe fixtures. |
| Nested 7z/LZMA main package | Implemented | TeraCopy, Devolutions, and BenchMate fixtures. |
| Web `MainAppURL` | Implemented | A controlled 8.6 web build validates URL precedence, external role-6 and role-7 siblings, and `Download` selection without fetching the package. |
| External MSI/CAB resources | Implemented | The footer count, ANSI/Unicode sibling tables, role projection, safe sibling resolution, missing-media warnings, extraction, and nested MSI selection are validated against controlled 6.3 and 6.4 builds. |
| Classic x86/x64 selection | Implemented | Cjwdev, TeraCopy, and FxSound mixed package evidence. |
| ARM64 fixed path | Implemented | FxSound ARM64 fixture. |
| MSI/MSIX platform wrapper | Implemented | A controlled 23.9 sparse-package build validates MSI selector `(1, 0)`, MSIX selector `(1, 18)`, `AppxVersion`, `AppxPkId`, embedded extraction, and operating-system selection evidence. Direct MSIX/AppX still stays with the package parser. |
| AES archive | Implemented as detection and rejection | The native decoder reports encrypted headers and entries. The controlled Advanced Installer 8.6 regression asserts rejection with an AES-256 error. It does not independently assert handle lifetime or exercise both encryption routes. |
| Unknown transform | Implemented as opaque | Extraction fails with a structured error without copying undecoded bytes. |
| Exact EXE builder version | Conditional | Reported only when explicit configuration preserves it. |
| Exact MSI builder version | Implemented | `SummaryInformation.CreatingApp`, including official 6.4, 8.6, 23.9, and 24.2.1 builder MSIs and TI-Nspire 10.3. |
| Project schema | Conditional | Reported only from an explicit compiled key; no inference from release number. |
| Commercial edition | Intentionally unavailable | Generated media normally does not preserve the build license. |
| Prerequisite execution semantics | Implemented static projection | Controlled 8.6 file, compressed, force-install, and URL prerequisites validate catalog payloads plus `AI_PreRequisite` and `AI_AppSearchEx` metadata. `MissingCondition` is parsed with MSI grammar, search rows are joined through exact referenced symbols, and explicit caller properties produce `True`, `False`, or `Unknown`. Child elevation and actual silent behavior still require child analysis or VM validation. |

#### Fixture policy

Historical official builders and generated media belong in the persistent sibling `Dumplings-TestFixtures` cache. Builders and generated installers run only in the checkpointed Hyper-V VM. CI should skip unavailable historical downloads and avoid reading a user's Downloads, Temp, Sandbox, or submission-installer directory.

Official 6.3, 6.4, 8.6, and 23.9 builders produced controlled EXE media inside the Hyper-V VM. Version 6.3 establishes the ANSI v0 catalog and external sibling table, version 6.4 establishes the Unicode v0 catalog and sibling table, version 8.6 establishes the Unicode v1 catalog with transform words, web media, prerequisites, and AES-protected payloads, and version 23.9 establishes the mixed MSI/MSIX selector route. Their nested MSI `SummaryInformation.CreatingApp` values independently confirm the builder versions. The generated installers and sibling resources are cached by version under `Dumplings-TestFixtures/Builders/AdvancedInstaller`. Do not execute them on the host.

Official archived `advinst.msi` captures identify Advanced Installer 0.1, 0.4, and 1.3 builder packages. They establish that early Advanced Installer distribution was MSI-based, but they do not validate the EXE bootstrapper introduced afterward. A third-party 6.2 archive is retained only as provenance-labeled research material because its unsigned repack cannot serve as an authoritative format fixture and is not executed.

#### Behaviorally distinct real fixtures

| Fixture | Route |
| --- | --- |
| TI-Nspire Computer Link | Direct MSI, exact Advanced Installer 10.3 MSI authoring evidence. |
| TeraCopy 3.9 | Nested archive and classic x86/x64 suffix selection. |
| Cjwdev AD Account Reset Tool | Two architecture-selected MSI paths. |
| FxSound | Mixed x86/x64 package plus separate fixed ARM64 media. |
| Devolutions Server Console | Footer before a large Authenticode tail and nested archive. |
| BenchMate | More than 2 GiB, nested package extraction, and performance watchdog. |
| Controlled 23.9 sparse-package wrapper | Operating-system selection between an embedded MSI and selector `(1, 18)` MSIX, including package identity and minimum-Windows-version configuration. |
| Controlled 24.0, 24.1, 24.2, and 24.2.1 embedded-MSI wrappers | Structure 100, `classic-unicode-v1`, and one selected embedded MSI per build. The engine evidence and AIP pin the compiler version. The nested MSI records the evaluation product name in `CreatingApp`, so the parser reports no explicit builder version from that field. |

#### Highest-value additions

Controlled EXEs from 1.4, 1.8, 3.6, 4.4, and 6.1 are still missing. They would test whether these releases share the ANSI v0 route or need a different footer, catalog, compression, or selection profile.

The [fixture recipe](../../../../../../Modules/Dumplings.Plugins/Tests/AdvancedInstaller/Fixtures/24.2.1/README.md) and [parameterized regression](../../../../../../Modules/Dumplings.Plugins/Tests/AdvancedInstaller/AdvancedInstaller.Tests.ps1) cover one embedded-MSI project per listed 24.x builder. They do not verify web, multi-platform, or external-resource builds for those releases or extend the catalog's inferred range.
