# Wise parser implementation

See the [family overview](overview.md) for supported formats and source references.

## Parsing behavior

### Detection order

`Get-WiseStructuralContext` receives a caller-owned stream. For PE media it checks for a validated `.WISE` MSI record, then a direct WiseScript overlay, then nested PE candidates found in `.rsrc`. For MZ media without a PE layout, it checks for NE and asks the SabreTools model for the Wise overlay offset. Overlay candidates require a decoded, checksummed WiseScript member; a direct `.WISE` MSI instead requires MSI record validation.

This order prevents common `Wise` strings, an incidental `.WISE` section name, CFB magic in arbitrary data, or an MZ sequence in resources from classifying a non-Wise executable.

### Managed WiseScript reader

The parser loads pinned MIT builds of `SabreTools.IO` and `SabreTools.Serialization` through the shared race-safe managed-assembly loader. The Serialization assembly is rebuilt with two unconditional console diagnostics removed. Public types and parsing behavior are unchanged. Dumplings does not execute WiseUnpacker or another external extractor.

SabreTools supplies NE and WiseScript object models. Dumplings owns all trust-boundary checks, metadata authority decisions, extraction, diagnostics, and WinGet projection. A reader exception after a valid header and checksummed script member becomes `Wise.Metadata.ScriptModelUnsupported` and never triggers arbitrary string recovery.

### Detection versus full parsing

`Test-WiseInstaller` performs structural context parsing and does not parse nested MSI tables. `Get-WiseInfo` also extracts the exact nested MSI when present and calls `Get-MsiInstallerInfo` once. The parser reuses that MSI result for product identity, scope, architecture, associations, installation location, and ARP metadata.

`Get-WisePartialMsiInfo` returns `Status: Supported`, a CRC-validated absolute range, and the selective reader's `Info` for a direct uncompressed `.WISE` record. The outer status describes range support; `Info` can still be incomplete, as the TI Connect DIFAT regression demonstrates. On a recognized WiseScript route it returns `Status: Unsupported` and `Reason: NoDirectMsiRange`, even when full analysis can find a nested MSI. See `Modules/Dumplings.Plugins/Tests/Installers/EmbeddedMsiPartial.Tests.ps1`.

## Limits and gaps

### Bounds and integrity

The parser enforces a 64 MiB script-member limit and a 4 GiB per-MSI or per-payload limit. Header lengths, member lengths, overlay offsets, payload-relative ranges, PE section ranges, resource ranges, and certificate boundaries are checked before reading or allocating. Every Wise raw-Deflate member used by the parser must match its trailer CRC32. Payload records also match the catalog CRC32 when it is nonzero. `.WISE` MSI records require the MSI CFB root CLSID and the record CRC32.

Optional overlay size slots in some Wise 9 prerequisite wrappers do not describe physical members. The parser attempts a bounded decode at the current position and records `Wise.Extraction.HeaderSlotNotPhysical` when a non-required slot fails. It does not advance the member cursor on that path.

### Diagnostic policy

Raw Wise results return context-neutral diagnostics. The analyzer or manifest workflow assigns scenario-specific levels.

| Id | Meaning |
| --- | --- |
| `Wise.Metadata.NestedMsiAuthority` | an exact validated MSI supplies installed-product identity |
| `Wise.Installability.NestedMsiInteractiveOnly` | the wrapper route does not prove unattended nested installation |
| `Wise.Metadata.ScopeUnresolved` | nested MSI evidence does not prove one scope |
| `Wise.Metadata.ScriptModelUnsupported` | physical WiseScript is valid but its state dialect is unsupported |
| `Wise.Metadata.ExternalDllEffectsOpaque` | an external DLL can produce unmodeled effects |
| `Wise.Metadata.MultipleArpEntries` | multiple literal custom uninstall identities exist |
| `Wise.Metadata.ScriptArpConditionsRequireValidation` | one custom row exists but its active branch is not proven |

## Performance considerations

### Stream ownership

Public functions resolve the filesystem path before managed access. Internal helpers accept readable, seekable streams and preserve caller ownership. Bounded views isolate nested PEs, compressed members, and payload records. Full analysis stages MSI and candidate PE files in scratch. Full analysis and extraction attempt to remove their scratch directories in `finally`.

### Performance

Structural analysis uses one open installer stream. Full information also reads path-based PE version metadata separately. Nested MSI discovery materializes at most 16 executable payload candidates and stops at the first structurally valid `.WISE` MSI record. Payload candidates stream to disk. The WiseScript state member is capped and parsed through typed managed objects.

`Modules/Dumplings.Plugins/Plugins/Installer.Wise/Plugin.psd1` loads `Libraries/Installers/Wise.psm1`. It uses the pinned assemblies in `Assets/Assemblies`; their build record and console diagnostic patch are in `Source/Managed/Wise`.

## Representative fixtures

### Coverage

#### Validated artifacts

The cases below correspond to `Modules/Dumplings.Plugins/Tests/Installers/Wise.Tests.ps1`. The MSI cases assert exact extraction sizes and hashes. The historical NE cases distinguish a decoded Wise 7.01 catalog from legacy overlays whose script model is unresolved.

| Artifact | Route | Validated behavior |
| --- | --- | --- |
| Texas Instruments TI Connect 4.0.0.218 | `WiseSection/Msi` | exact `.WISE` MSI range and CRC32, ProductCode, UpgradeCode, machine scope, Wise MSI builder, `INSTALLDIR`, MSI ARP ownership, and `.8xp` association |
| [Francotyp-Postalia NavigatorPlus 1.42 x86](https://www.fpmailing.co.uk/support/navigatorplus-support) | `ResourceLauncher/WiseScript` | nested PE at resource offset, Wise 9.02 source metadata, four payload records, exact nested x86 MSI, product metadata, required elevation evidence, and interactive-only parser projection |
| [Francotyp-Postalia NavigatorPlus 1.42 x64](https://www.fpmailing.co.uk/support/navigatorplus-support) | `ResourceLauncher/WiseScript` | same route with a distinct x64 MSI payload and checksum |
| Archived Wise 7.01 builder setup | `NewExecutable/WiseScript` | NE overlay location, extended header, script state, 577 payload records, variables, execution records, and candidate custom ARP row |
| Archived Wise 5 builder setup | `NewExecutable/WiseScript` | NE overlay, legacy header, Deflate framing, output size, and CRC32; state dialect unresolved |
| Archived Wise 6 builder setup | `NewExecutable/WiseScript` | NE overlay, legacy header, Deflate framing, output size, and CRC32; state dialect unresolved |

The Navigator x86 outer file SHA256 is `CD1DF5C8CC990548D1E4C8EC5FD0DB12597C11C8D7F4E760287B08F5FA0716E7`. Its extracted MSI SHA256 is `A479C35EBCE11739BFB56E2A4E68C4D2199AEA698390E648EAF9219769D25DF0`. The Navigator x64 outer file SHA256 is `7D740E864BCE3984E74FD5FC816B09EDB4A25700428551CD98B890F6200EE1CC`. Its extracted MSI SHA256 is `6DE58160CCA1612E7158B2644505929E1A0CEB99BCC7B4F240ACCD30EDF8C936`.

#### Supported capabilities

The current parser supports PE and NE detection, WiseScript header and CRC validation, and state projection for layouts exercised by the Wise 7.01 and Wise 9.02 fixtures. It returns WSE globals, variables, payload catalogs, registry and execution evidence, and custom ARP candidates where decoded. Validated direct and nested MSI routes supply MSI-owned identity, scope where explicit, architecture, and associations.

#### Known limits

Wise 5 and 6 state-machine action framing is not decoded by the pinned reader. Their container identity and checksummed script member are supported, but ProductCode, ARP values, and file catalogs remain unresolved.

The parser does not evaluate the complete WiseScript control-flow graph. Custom ARP rows remain candidates until VM evidence establishes active branches. External DLL effects, runtime environment values, downloads, generated uninstallers, and nested process side effects remain opaque.

`Expand-WiseInstaller` exports one exact MSI from a direct `.WISE` section or a selected WiseScript payload. It treats `DestinationPath` as a file path, enforces the `.msi` suffix, and returns a `FileInfo` or no result on collision skip. If omitted, a temporary-named MSI destination is chosen and the output is left for the caller. There is no public all-file extraction mode; a WiseScript-only package without a validated MSI cannot be exported.

Builder packages for Wise 8, 8.12, 8.14, 9, 9.01, and 9.02 are available as research media, but a builder's own installer is not necessarily representative of media emitted by that version. Add generated application fixtures before claiming a new format profile or behavior boundary.

#### Next evidence priorities

The highest-value remaining work is a source-backed Wise 5/6 state decoder, controlled Wise 8 and 9 application media, VM comparison for a pure WiseScript custom ARP package, and public all-file extraction with explicit handling for condition-dependent duplicate destinations. These gaps must not be filled by product-string guessing.
