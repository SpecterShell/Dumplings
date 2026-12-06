# Paquet Builder parser implementation

See the [family overview](overview.md) for supported formats and source references.

## Parsing behavior

### Detection

Detection starts with a valid PE. Split3 takes precedence when there are independently catalogued payload and runtime 7z archives, regardless of version-resource identity. The other routes require matching Paquet identity text in PE version fields. Classic needs `DESCRIPTION`, `DVCLAL`, and `PACKAGEINFO` plus a validated GPacker envelope with a declared ZIP start; a complete ZIP and readable controller/GAF are separate checks. Cabinet2 needs an MZ-prefixed `ENG`, a valid `ISFX` descriptor, and a readable cabinet at the declared payload offset. Legacy2 needs one payload 7z plus MZ-prefixed `ENG`. Resource2 needs one payload 7z plus a `GP` runtime resource with valid outer framing.

Marker strings and file extensions alone are hints. A truncated Classic capture can still pass classification if the envelope and its CRC are valid. Missing or invalid ZIP or controller data then limits metadata and blocks installed-file extraction.

### Parse pipeline

`Get-PaquetBuilderArchiveData` resolves the source path, opens the installer, parses PE layout and resources, decodes bounded configuration, and classifies archive candidates. Archive contexts are closed after cataloging. `Get-PaquetBuilderInfo` projects file names and range summaries, along with common metadata, ARP evidence, system effects, diagnostics, and unresolved fields. It does not return an open archive.

During metadata analysis, a payload 7z with exactly one MSI can be staged and parsed while its archive is open. Selection for installed-product metadata happens later and depends on the route. Cabinet analysis stages the exact cabinet range and, when applicable, its sole MSI. The parser attempts to remove scratch files in `finally`. Split3 runtime metadata is read from already-open archive entries. For the UPX-packed 3.0 and 3.2 fixtures, the parser validates the UPX header, compressed and expanded Adler-32 values, LZMA properties, saved PE header, section ranges, executable filter, and relocation stream. The reconstructed image sent to the native scanner excludes the installer overlay.

### Extraction

`Expand-PaquetBuilderInstaller` returns exported `FileInfo` objects. `-ArchiveKind` defaults to `Payload`; `Runtime` selects runtime outputs, and `All` puts the two groups under `Payload` and `Runtime`. Omitted `Name` selects all files. The default collision action is `Prompt`. Temporary analysis material is separate from public output, which is not rolled back if a later write fails.

Classic payload extraction maps ordered GAF members to controller destinations. `{app}` becomes a path below the requested root and other destination classes go below `_destinations`. Cabinet2 uses the exact ISFX cabinet range. Legacy2, Resource2, and Split3 use validated 7z ranges for their payload. Without a runtime archive, runtime extraction exports RCDATA resources. MZ-prefixed `ENG` gets an `.exe` suffix; a decoded GP resource produces `ENG.exe` and, if present, the raw encoded `ENG.tail.bin`. Other resources use `.bin`. `RuntimeFiles` lists runtime archive entries or the GP outputs; it is not an inventory of every RCDATA export. `PackageConfiguration` holds the semantic view when decoding succeeds.

All output paths pass traversal checks. Aggregate expanded bytes, entry counts, recursion, record counts, metadata bytes, PE mapping, and archive sizes are bounded.

## Limits and gaps

### Decoder boundaries

Classic GPacker, Classic GAF zlib members, `@GDG` LZHUF, `AP32` aPLib, outer `GP` LZMA, inner `GP` LZMA, and UPX/LZMA launcher images each have an independent size bound. CRC32 or Adler-32 is checked where the format supplies one. The inner 2.9 frame has no proven checksum field, so successful decoding also requires exact output length, bounded input residual, one unambiguous `GINFOS`, unique resource names, and exact resource-table termination.

The aPLib decoder is an independently written Apache-2.0 implementation based on format behavior and disassembly. Restrictively licensed reference source was not copied. The GPacker decoder is similarly isolated in managed source and never requires an external executable.

### Diagnostics

Parser diagnostics are context-neutral. A failed required envelope check can reject a route. A failure in additive metadata decoding, such as a corrupt packed PE image on otherwise valid Split3 media, can leave the container classification intact. Incomplete call-site scanning, unsupported GINFOS commands, dynamic scope, absent ARP identity, and unresolved destinations remain diagnostics.

`PackageConfigurationError` does not silently discard a structurally proven family. It becomes `PaquetBuilder.Metadata.PackageConfigurationInvalid` with the exact ISFX or GP range. A confirmed route with a malformed payload archive still fails extraction and never returns partial files as trusted output.

## Performance considerations

### Performance

Analysis catalogs bounded archives and reads selected runtime metadata while they are open. Extraction can reopen a range after classification. Native scanning caps mapped PE bytes at 256 MiB, excluding the overlay. Runtime metadata has a 4 MiB limit; Classic control and controller data use separate 64 MiB and 256 MiB limits. Classic GAF input can spill to a temporary seekable stream. Managed decoders load through the shared guarded source loader.

## Implementation mapping

- `Modules/Dumplings.Plugins/Plugins/Installer.PaquetBuilder/Plugin.psd1`
- `Modules/Dumplings.Plugins/Plugins/Installer.PaquetBuilder/Libraries/Installers/PaquetBuilder.psm1`
- `Modules/Dumplings.Plugins/Plugins/Installer.PaquetBuilder/Libraries/Installers/PaquetBuilderFormatCatalog.psd1`
- `Modules/Dumplings.Plugins/Plugins/Installer.PaquetBuilder/Source/Managed/PaquetBuilder/PaquetBuilderClassicDecoder.cs`
- `Modules/Dumplings.Plugins/Plugins/Installer.PaquetBuilder/Source/Managed/PaquetBuilder/PaquetBuilderApLibDecoder.cs`
- `Modules/Dumplings.Plugins/Plugins/Installer.PaquetBuilder/Source/Managed/PaquetBuilder/PaquetBuilderPeScanner.cs`
- `Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Libraries/Infrastructure/Archive.psm1`

## Representative fixtures

### Extending coverage

Add a structural profile only after comparing at least one complete fixture with existing routes. A new command projection must preserve raw arguments and line numbers and must not interpret dynamic expressions as literals. A new native scanner shape needs bounded instruction decoding plus a fixture that proves both positive and negative behavior. Update [Coverage](#coverage) with the fixture and remaining limitation.

### Coverage

#### Persistent fixture matrix

| Cached generation | Structural result | Metadata and extraction coverage | Remaining limitation |
| --- | --- | --- | --- |
| 2.6 incomplete capture | Classic route and GPacker CRC verified | Route classification | Following ZIP is truncated, so package effects are unavailable |
| 2.6 complete | Classic controller, GAF, installed files, shortcuts, registry, associations, and executions | Machine scope and `pbp`/`pbr` associations | No visible uninstall key and no literal absolute `{app}` root |
| 2.7 non-MSI | ISFX, `@GDG`, named resources, GINFOS, and cabinet files | Child `setup.exe` execution | Child ARP identity and scope require nested analysis or VM evidence |
| 2.7 MSI | ISFX, configuration, cabinet, GINFOS, MSI ProductCode and UpgradeCode | Exact nested MSI and cabinet extraction | MSI scope is not explicit in the fixture |
| 2.8 MSI | AP32, named resources, GINFOS, 7z payload, MSI ProductCode and UpgradeCode | Exact nested MSI ownership | Wrapper scope and final destination are dynamic |
| 2.9.1 | Outer and inner GP/LZMA, named resources, GINFOS, 7z payload | Script-selected `Setup1.msi`, ProductCode, UpgradeCode, and ARP tuple | Scope and final destination remain dynamic |
| 2.9.5 and 2.9.6 | Full GP/LZMA program and payload | Machine scope, `PaquetBuilderSetup89`, exact ARP tuple, install path, icon, uninstall string, registry writes, shortcuts, operations, and three extensions | `AUTOSC` internals remain unsimulated; explicit association writes are already parsed |
| 3.0 and 3.2 | Split archives, UPX 13/LZMA launcher image, and runtime catalogs | Exact native assignments, `GDGSoftPB300` ARP identity, machine scope, `%ProgramFiles%\Paquet Builder 3`, payload/runtime extraction, and silent-state evidence | Arbitrary native branches remain outside the scanner |
| 3.6 | Split archives and native evidence | ProductCode, machine scope, and default location | Arbitrary native branches remain outside the scanner |
| 20.1 and 21.0 | Split archives and native evidence | ProductCode, machine scope, default location, runtime catalog | Strict version-resource parsing uses the Windows fallback on these historical layouts |
| Current | Split archives and native evidence | ProductCode, payload/runtime catalogs, silent evidence, user and machine alternatives | Scope and default location are conditional by design |

Two exact 1 MiB archived responses fail structural detection because they are incomplete captures. They are not parser regressions.

#### Tested integrity paths

`Modules/Dumplings.Plugins/Tests/Installers/PaquetBuilder.Tests.ps1` covers archive roles independent of physical order, zero-length entries, incomplete and complete Classic cases, Cabinet2 MSI and non-MSI payloads, AP32 CRC failure, the GP runtime output names, script-selected MSI ownership, native assignment parity for 3.0 and 3.2, and preservation of container evidence after packed-image corruption.

#### Remaining useful work

The Classic absolute application root and 2.7 non-MSI child identity are not stored in the decoded parent structures; resolve them through VM or nested-installer evidence without guessing. Native branches whose variable values come from dialogs, registry reads, or external functions remain intentionally unresolved.

Potential future fixtures include a hidden ARP row, explicit user-scope GINFOS package, conditional multiple uninstall keys, a protocol registration, multiple MSI payloads with one `PBExecMSI` target, and a modern package whose native code computes its uninstall key. These are fixture needs and are no reason to weaken current validation.
