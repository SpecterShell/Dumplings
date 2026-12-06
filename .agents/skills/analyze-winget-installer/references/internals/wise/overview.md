# Wise installer internals

This reference describes the Wise Installation System structures and runtime behavior consumed by Dumplings. Use the [Wise workflow](../../families/wise/workflow.md) when analyzing a package or authoring a WinGet manifest.

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

### Current structural routes

| Route | Physical structure | Current support |
| --- | --- | --- |
| `NewExecutable/WiseScript` | 16-bit NE host plus WiseScript overlay | The Wise 7.01 fixture yields state records. The Wise 5 and 6 fixtures yield validated headers and WiseScript members without a decoded state model |
| `WiseScript/Overlay` | PE host plus WiseScript overlay | Header, state records, file catalog, registry actions, execution actions, and nested Wise MSI selection |
| `ResourceLauncher/WiseScript` | vendor PE with a WiseScript PE starting in `.rsrc` | Bounded nested PE, WiseScript records, and exact MSI extraction when a payload owns a validated `.WISE` record |
| `WiseSection/Msi` | PE `.WISE` section containing one complete MSI and CRC32 | Exact MSI range, checksum, metadata, associations, architecture, scope, and install-location property |

`FormatProfile` distinguishes `LegacyOverlay`, `ExtendedOverlay`, `SourceOverlay`, and `WiseSectionMsi`. The profile is derived from physical header fields and does not depend on PE version strings.

### Architecture

#### Product families

Classic Wise Installation System and Wise InstallMaster compile procedural WiseScript projects into native setup executables. Wise for Windows Installer packages an MSI database behind a Wise PE launcher. Wise Package Studio and later Symantec releases contain other tooling, but their product names alone do not identify the layout of a distributed setup.

The parser reports physical routes and never treats the marketing version as dispatch authority. An NE-hosted WiseScript installer and a PE-hosted WiseScript installer can share the same script and payload framing. A WiseScript wrapper can also contain a Wise for Windows Installer payload.

#### Runtime layers

```text
outer process
+-- DOS/NE or DOS/PE loader
+-- command-line parser and elevation policy
+-- WiseScript interpreter
|   +-- variables and event blocks
|   +-- file and registry actions
|   +-- process and DLL calls
|   `-- install-log and uninstaller generation
`-- optional nested process
    +-- Wise `.WISE` MSI launcher
    `-- Windows Installer service and MSI database
```

The outer executable's machine type describes the bootstrapper. It does not prove the installed payload architecture. The MSI template and extracted application binaries are stronger architecture evidence.

#### Identity domains

Wise media can contain several identifiers with different purposes.

| Identity | Source | Use |
| --- | --- | --- |
| Wise project title | WSE global data or script variables | UI and possible custom ARP display name |
| WiseScript uninstall-key suffix | literal registry actions | candidate EXE ProductCode |
| Resume or Run-key token | temporary script registry action | setup continuation only, never ProductCode |
| MSI ProductCode | nested MSI Property table | Windows Installer product and MSI ARP identity |
| MSI UpgradeCode | nested MSI Property table | Windows Installer upgrade family |
| PE ProductVersion | launcher version resource | outer runtime or vendor launcher version; not automatically package version |

#### Trust boundaries

The parser does not execute WiseScript. It decodes bounded records and projects deterministic operands. External DLL calls, downloaded files, environment-dependent branches, user choices, and generated uninstaller behavior remain runtime evidence.

The MIT SabreTools reader supplies typed NE and WiseScript records. Dumplings owns route detection, stream bounds, Deflate and CRC validation, metadata authority, diagnostics, and WinGet projection. The parser never invokes WiseUnpacker or another extractor executable.

### Format history

#### Verified generations

| Builder media | Host | Overlay profile | State-machine status | Evidence |
| --- | --- | --- | --- | --- |
| Wise 5 | NE | `LegacyOverlay` | Header and checksummed WiseScript member supported; state records unresolved | archived `WISE5.EXE`, SHA256 `E54AEA1FD14C4DDFA6DD3B5E0BF0F34BC9207769DAA026C2E5D407B5D3975B31` |
| Wise 6 | NE | `LegacyOverlay` | Header and checksummed WiseScript member supported; state records unresolved | archived `WISE6.EXE`, SHA256 `B3D6D1007351C0BF0FDEDD9235E428E2BEE066BCF8774B0C4EBF3A0E6BBCEFDE` |
| Wise 7.01 | NE | `ExtendedOverlay` | State records, file catalog, variables, registry actions, and execution actions supported | archived `WISE701.EXE`, SHA256 `33C395771CFBDDF220D5BEF5E05F327171033B9DCE982648E26A7FA06B7EDABF` |
| Wise 9.02 | PE or nested PE | `SourceOverlay` | State records and embedded WSE global data supported | both [NavigatorPlus 1.42 installers](https://www.fpmailing.co.uk/support/navigatorplus-support) |
| Wise for Windows Installer | PE `.WISE` section | `WiseSectionMsi` | Exact MSI and trailing CRC32 supported | Texas Instruments TI Connect 4.0.0.218 |

The archived Wise 8 and 9 builder installers are not themselves proof of the setup format emitted by those builders. Their outer packaging may use a different bootstrapper. Generated application media or a distributed application installer is required before adding a route.

#### Header evolution

`LegacyOverlay` ends after the declared EOF DWORD. The next bytes are the first Deflate member. `ExtendedOverlay` adds DIB sizes and an endianness marker. `SourceOverlay` also carries the compressed WSE source-listing member and character-set information. The parser selects these tails by bounds and known markers without guessing a version number.

#### Later products

Wise Package Studio and Symantec-branded tooling continued to produce MSI-oriented packages after the classic WiseScript releases. A package builder string in an MSI is metadata evidence; it does not prove that its outer executable uses the classic overlay. Route each artifact from its bytes.

#### Unsupported history

Wise 5 and Wise 6 state-machine action framing is structurally different from the currently decoded record set. The parser validates the launcher, overlay header, compressed member sizes, output size, and CRC32, then returns `Wise.Metadata.ScriptModelUnsupported`. It does not scan arbitrary strings to fill ProductCode or AppsAndFeaturesEntries.

## Binary structure

[Container layouts and record framing](binary-format.md#binary-structure).

## Detection invariants

[Structural detection rules](parser-implementation.md#detection-order).

## Metadata projection

[Field sources and runtime evidence](metadata-model.md#metadata-projection).

## Bounds and malformed input

[Validation and extraction limits](parser-implementation.md#limits-and-gaps).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](parser-implementation.md#limits-and-gaps).

## Implementation mapping

[Plugin files and implementation entry points](parser-implementation.md#wise-parser-implementation).

## Representative fixtures

[Fixture coverage and regression evidence](parser-implementation.md#coverage).

## Source references

- [WiseUnpacker](https://github.com/mnadareski/WiseUnpacker), an MIT-licensed Wise container research tool maintained by Matt Nadareski
- [SabreTools.Serialization](https://github.com/SabreTools/SabreTools.Serialization), whose MIT-licensed NE and WiseScript readers are used by the parser
- [Wise Installation System archive](https://archive.org/details/wise-installer), used for Wise 5 through 9.02 builder media and runtime comparisons
- [Wise Installation System at WinWorld](https://winworldpc.com/product/wise-installmaster/9x), used to cross-check product chronology
- [Archived Wise download host](https://web.archive.org/web/*/http://209.104.132.210/*), used to locate historical vendor media
- [NavigatorPlus support](https://www.fpmailing.co.uk/support/navigatorplus-support), the vendor support page that publishes the supplied 1.42 x86 and x64 installers
