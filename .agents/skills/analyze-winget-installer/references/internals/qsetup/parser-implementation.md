# QSetup parser implementation

See the [family overview](overview.md) for supported formats and source references.

## Parsing behavior

### Structural detection

The parser treats preamble, records, terminal structure, and `Setup.txt` as one chain.

```text
candidate PE
+-- locate physical overlay
+-- select exactly one preamble grammar
+-- bind optional split descriptor to an exact companion
+-- enumerate adjacent bounded zlib records
|   `-- validate every decoded |Name[*]?|Stamp| NUL header
+-- stop at exact EOF or a validated footer and certificate boundary
+-- bind footer overlay offset and count to the enumerated stream
`-- require Setup.txt with SET_COMPOSER_BUILD directly or in a bounded nested setup
```

This is the complete inspection route. The native registry calls `Test-QSetupStructure`, which requires a complete layout with a split descriptor, a footer and records, or a non-direct preamble and a record named `Setup.txt`. It does not read directive bodies, resolve companions, or unwrap nested setups. The public `Test-QSetup` attempts inspection and has a separate framing fallback for a complete zero-record split kernel.

### Media routing

Single-file media reads records from the PE overlay. Split media requires a caller-supplied companion matching the kernel's name, preamble, descriptor secret, and declared length when present. These comparisons bind the files structurally without verifying a cryptographic signature. Spanned media joins explicitly supplied `.001`, `.002`, and later parts in strict numeric order. External payload descriptors resolve only from explicit files or directories. Nested inspection defaults to two wrapper levels, with `MaximumWrapperDepth` accepting 0 through 4. Installed extraction follows nested media through a separate recursive path without that shared depth counter.

The parser does not discover adjacent parts automatically. A gap in supplied span parts or a missing, ambiguous, or mismatched split companion fails that route. A missing non-SFX file is retained as unresolved payload evidence and fails if selected for extraction.

### Extraction

Default extraction follows the installed payload catalog, removes numeric physical prefixes, and writes paths relative to the application root. Other deterministic roots are isolated below `_destinations`, and unresolved destinations go below `_unresolved`. `-RawRecords` exports physical records below `_qsetup\records` without following a nested wrapper.

Omitted `Name` means every mapped installed file. Selection matches the installed path or raw record name, with leaf-name matching from the shared helper. The command returns `FileInfo` objects for files written and throws if none are returned. It applies one 16 GiB expanded-output budget by default. A failed embedded or external copy closes its streams without removing its partial output or rolling back earlier files.

### Structural dispatch

The parser treats preamble, record stream, terminal structure, and `Setup.txt` as one validation chain. No individual marker is sufficient.

```text
candidate PE
+-- locate raw PE overlay
+-- choose exactly one preamble grammar
+-- validate an optional split descriptor and bind its exact companion
+-- walk adjacent length-prefixed zlib records
|   `-- validate every decoded |Name[*]?|Stamp| NUL header
+-- stop only at exact EOF or a validated footer/certificate boundary
+-- bind footer overlay offset and count to the parsed stream
`-- require Setup.txt with SET_COMPOSER_BUILD, directly or in a bounded nested setup wrapper
```

The preamble route determines where records begin. The terminal route validates where they end. `FormatGeneration` is the resulting structural label; it is not copied from `SET_COMPOSER_BUILD` or PE resources. A compatible unrepresented release can use a known route when all structural predicates pass, but its claimed version does not relax those predicates.

## Limits and gaps

### Diagnostics and bounds

Malformed execution arrays, host-dependent conditions, external companions, downloads, external DLLs, unresolved paths, and blank-name uninstaller gaps produce structured diagnostics. A readable `Setup.txt` can produce an incomplete result even if the terminal structure fails. Consult `CanExpand`, `CanExpandAllPayloads`, and the record-table diagnostics; do not treat any metadata result as proof of a complete table.

The parser bounds preamble and descriptor bytes, record count, compressed member size, decoded header length, `Setup.txt` bytes, certificate bytes, recursion, selective analysis, reconstructed media, and aggregate extraction. It rejects arithmetic overflow, path traversal, duplicate destinations, malformed zlib data, count mismatch, footer mismatch, invalid certificate envelopes, and trailing bytes outside a supported route.

### Bounds and ownership

Layout and record readers accept caller-owned seekable streams and restore the layout reader’s original position. The parser bounds preamble and descriptor size, certificate size, record count, compressed record length, decoded configuration size, record-header length, nested-wrapper depth, selective payload analysis, reconstructed spanned-media size, and aggregate extraction output. Extraction resolves source and destination paths before managed I/O, rejects traversal, and delegates collision policy to the shared extraction helper.

Layout enumeration decodes a header of at most 4,096 bytes plus its NUL marker from each bounded zlib member. The layout caps the count at 100,000 records and the compressed length at 2 GiB per record. Full reads of `Setup.txt` are capped at 16 MiB. The reconstruction limit for spanned media is 32 GiB, separate from extraction's output budget. A record can pass header enumeration but fail when a later call reads its full body.

### Known gaps

- QSetup 6.0 uses the `Legacy3-6` double-pipe container and a distinct 67-field `TransitionalFourCommand` action route. Archived QSetup 9.1, 10.0, and 11.0 media confirm the versioned-preamble, legacy-footer, and six-command route reported as `Legacy7-11`.
- No separately branded tiny or tiny-verbose grammar was found in the available QSetup 12 builder documentation. The parser supports the structurally observable form: a bounded outer QSetup record containing an inner QSetup setup, and labels it `NestedSfxWrapper` without inventing a product name for the wrapper.
- Blank-name uninstaller generation remains unresolved for QSetup 8 through 11 when no compiled uninstall shortcut exists. Exact shortcut targets are authoritative, the QSetup 1 through 7 fallback is `UnInstall_<stamp>.exe`, and the VM-proven QSetup 12 fallback is `<media>_<stamp>.exe`. Production AGTEK media built by a modern Composer independently confirms the `<media>_<stamp>.exe` route (`TrackworkSetup64_21377.exe`). Runtime disassembly shows both the Composer and the Engine treat the name as the computed `UnInstallExePath` variable and not a stored literal template, so closing the 8 through 11 gap requires compiling a probe with a period Composer. The 8.1 Composer installer embeds its `Stub.exe` runtime template, extracted for that future work.
- Host-dependent Execution Engine predicates, arbitrary external DLL side effects, and downloaded content cannot be resolved statically. The parser classifies and reports them for VM validation.
- Trailing shortcut flags and individual bits in numeric copy and destination flag words remain observed because no fixture isolates each bit's semantics. The complete numeric values are preserved.

## Performance considerations

### Stream ownership and performance

`Get-QSetupInfo` closes the initial layout stream before reading `Setup.txt` from its physical owner. Split media and payload export open the relevant media path separately. Each bounded zlib stream owns one declared member and cannot consume the following record. Selective PE analysis materializes the configured main executable and relevant adjacent files under a 512 MiB budget.

`Get-QSetupLayout` restores the position of a caller-owned stream. Parser-owned streams are disposed in `finally`, and removal of spanned, nested, and selective-analysis files is best effort. Returned nested and spanned catalogs clear temporary record `SourcePath` values and retain a logical `SourceRole`. They are evidence and are not reopenable handles to those files.

## Implementation mapping

- `Modules/Dumplings.Plugins/Plugins/Installer.QSetup/Plugin.psd1` registers `QSetup.psm1`. `Installer.QSetup.psd1` registers the native entry points through `Libraries/Installers/QSetupNative.psm1`.

### Implementation map

- `Modules/Dumplings.Plugins/Plugins/Installer.QSetup/Libraries/Installers/QSetup.psm1`: structural parsing, directive semantics, analysis, and extraction.
- `Modules/Dumplings.Plugins/Plugins/Installer.QSetup/Libraries/Installers/QSetupFormatCatalog.psd1`: verified route and uninstaller-formula catalog.
- `Modules/Dumplings.Plugins/Plugins/WinGet.Analysis/Libraries/Infrastructure/InstallerAnalyzer.psm1`: provider-neutral detection and orchestration.
- `Modules/Dumplings.Plugins/Plugins/WinGet.Analysis/Libraries/WinGet/WinGetAnalysis.psm1`: WinGet suggestion projection.

## Representative fixtures

- Eighteen cached archived Pantaray builder installers cover 1.0, 2.0, 3.0, 3.5, 4.0, 5.0, 6.0, 7.0, 7.5, and 8.1 structural routes.
- Pantaray QSetup 1.0.0.1, SHA256 `C9C3F625295DCB5CB3675B79DFEE8EB5C9FF9E4B7ADEB93D395AF53D40A70EFB`, establishes direct records, compact footer, comma-separated copy and shortcut lists, the legacy action layout, and the compiled `UnInstall_24376.exe` target.
- Pantaray QSetup 4.0.0.4, SHA256 `BFEC5B30D618A4624A2F1957425F7862C26238951218B4A7E4BEC07334E046FE`, establishes the double-pipe preamble and the five-field environment-operation route.
- Pantaray QSetup 5.0.0.0, SHA256 `606EF42EF079CC630F79D6E9013F65BE67EBA64E2D7AF99CEDBEA6F07089D629`, is the late observed double-pipe and legacy-action route and carries the compiled `UnInstall_17836.exe` target.
- Pantaray QSetup 6.0.0.0, SHA256 `B79B711D651C0C81B5C615F799355448F9E32A78613955AED297493833ACA455`, is the Tucows distribution preserved by Internet Archive and establishes the 67-field transitional action route without relying on product strings for dispatch.
- Pantaray QSetup 8.1.0.2, SHA256 `88C8F4BD3819696C765A1FF33935BA769BE6658DB9E1334FB1CD89FCA74C189C`, establishes the versioned preamble, modern action layout, legacy footer, undeclared certificate trailer, and explicit `un_qstp.exe` uninstaller.
- Pantaray QSetup 9.1.0.6, SHA256 `D1333B3ADED325EC53FAFEBBC1A1A25A0B98196CF3B23346F13F147A42444CCB`, confirms that the `Legacy7-11` structural route continues through QSetup 9 and carries an explicit `un_qstp.exe` uninstaller.
- Pantaray QSetup 10.0.2.1, SHA256 `DA057E341AE9B38AB2DB1E912C5A047561D2E601E2CE5F1AE765943216EF6724`, confirms the same legacy footer and six-command action layout with an explicit `uninstall_qstp.exe` name.
- Pantaray QSetup 11.0.0.0, SHA256 `C319CB5AF27757FFCB2333B02911C2F28964B57DE23B95278F9FFD22919133AB`, confirms the final observed `Legacy7-11` route before the marker-bearing QSetup 12 footer.
- Pantaray QSetup 12.0.0.5, SHA256 `E75A31A8E51757C9CA7C33EF836EAE8387139884F2C0B94A9BBD228EFA212ED7`, establishes the modern footer marker, current ARP and association directives, and more than one hundred mapped payloads.
- `AGTEK.Trackwork` 2.25.5.6, SHA256 `6EC7D39B466DF83024E1320A8755669CFA7FEB104166D615480D2FD17F42FE62`, provides a 241-record signed vendor setup with more than ten Execution Engine actions and nested VC runtime execution.
- A controlled QSetup 12 build establishes split-kernel authentication, raw split companions, non-SFX files, strict spanned concatenation, the generated `<media>_<stamp>.exe` name, 32-bit ARP view for ordinary I386 media, quoted `InstallLocation` and `UninstallString` values, and zero exit codes for `/hide` setup and generated uninstall. This research fixture remains outside source control.

### Coverage

#### Supported capabilities

| Capability | Legacy1-2 | Legacy3-6 | Legacy7-11 | Modern12 |
| --- | --- | --- | --- | --- |
| Structural detection | Yes | Yes | Yes | Yes |
| Metadata and directive parsing | Yes | Yes | Yes | Yes |
| Embedded payload catalog and extraction | Yes | Yes | Yes | Yes |
| Split media | Not verified | Not verified | Not verified | Yes |
| Spanned concatenation | Shared byte-join route, no separate fixture asserted here | Shared byte-join route | Shared byte-join route | Controlled and synthetic evidence |
| External non-SFX payloads | Shared explicit-file route | Shared explicit-file route | Shared explicit-file route | Controlled and synthetic evidence |
| Built-in ARP projection | Yes when literal | Yes when literal | Yes when literal | Yes when literal |
| Custom ARP and registry writes | where operation grammar matches | where operation grammar matches | Yes | Yes |
| Shortcuts and associations | compact routes | compact and extended routes | extended routes | extended routes |
| Execution Engine | legacy four-command layout | legacy or 67-field transitional four-command layout | six-command layout | six-command layout |
| Silent policy | documented switch plus dialog gate | same | same | same |
| Blank-name uninstaller fallback | verified | verified | verified only through 7 | verified |
| Payload architecture and dependencies | selective analysis | selective analysis | selective analysis | selective analysis |

"Yes" means the route is implemented and represented by stable media. Runtime-dependent conditions and child-process effects remain conditional evidence.

#### Persistent real fixtures

| Fixture | Route | Regression purpose |
| --- | --- | --- |
| QSetup 1.0.0.1 | `Legacy1-2` | direct records, compact footer, comma file lists, four-command actions, compiled `UnInstall_24376.exe` |
| QSetup 4.0.0.4 | `Legacy3-6` | double-pipe preamble and environment operation |
| QSetup 5.0.0.0 | `Legacy3-6` | late four-command action layout and compiled `UnInstall_17836.exe` |
| QSetup 6.0.0.0 | `Legacy3-6` | final double-pipe container with the distinct 67-field transitional action layout and compiled `UnInstall_17836.exe` |
| QSetup 8.1.0.2 | `Legacy7-11` | versioned preamble, six-command actions, legacy footer, undeclared certificate trailer, explicit `un_qstp.exe` |
| QSetup 9.1.0.6 | `Legacy7-11` | confirms the route beyond 8.1 and explicit `un_qstp.exe` |
| QSetup 10.0.2.1 | `Legacy7-11` | confirms legacy footer through 10 and explicit `uninstall_qstp.exe` |
| QSetup 11.0.0.0 | `Legacy7-11` | confirms the final observed legacy-footer generation and explicit `uninstall_qstp.exe` |
| QSetup 12.0.0.5 | `Modern12` | marker footer, current directives, associations, and more than 100 mapped payloads |
| AGTEK Trackwork 2.25.5.6 | `Modern12` | signed 241-record production package with nested VC runtime and more than 10 actions |

Additional archived builder media cover QSetup 2.0, 3.0, 3.5, 7.0, and 7.5. The QSetup 6.0 fixture is the August 2004 Tucows distribution preserved by Internet Archive. Controlled QSetup 12 media cover split kernel and companion authentication, raw external payloads, spanned concatenation, generated uninstaller naming, registry view, command quoting, and zero setup/uninstall exit codes.

#### Known gaps

| Gap | Current handling | Evidence needed to close it |
| --- | --- | --- |
| Blank-name uninstaller in QSetup 8 through 11 | leave `UninstallString` unresolved after explicit and shortcut routes fail | one controlled period-Composer project per distinct runtime boundary |
| Separately branded tiny or tiny-verbose grammar | report only bounded `NestedSfxWrapper` structure | builder documentation or media proving another physical grammar |
| Host-dependent Execution Engine predicates | retain condition and runtime-state category | scenario-specific VM evidence |
| External DLL effects | retain call evidence | static inspection of the exact DLL or VM comparison |
| Downloaded content | retain URL and action evidence without fetching | higher-level source workflow and installed-state validation |
| Trailing shortcut flags | preserve complete values as `ObservedFlags` | one-option builder diffs and installed shortcut comparison |
| Copy and destination flag bits | preserve numeric values | controlled projects isolating each bit |

#### False-positive controls

The native framing probe rejects incomplete layouts and footerless direct-record overlays. Full inspection requires a decoded `Setup.txt` with `SET_COMPOSER_BUILD`, but can report partial metadata from records preceding a malformed terminal structure. Future negative fixtures should include ordinary signed PE files with zlib resources and non-QSetup setup engines using `SET_` strings.

#### Validation expectations

A framing change needs malformed synthetic coverage and at least one distinct archived release. An operation grammar change needs a controlled one-operation project or a production record whose field meaning can be corroborated. ProductCode, scope, silent behavior, generated uninstall naming, and nested ownership require VM comparison when static evidence is conditional.
