# Astrum InstallWizard parser implementation

See the [family overview](overview.md) for supported formats and source references.

The public parser is `Get-AstrumInstallWizardInfo`. Detection, metadata readers, extraction, analyzer routing, and WinGet projection reuse that structural model. A caller should parse once and avoid invoking several `Read-*FromAstrumInstallWizard` functions over the same file.

## Parsing behavior

### Detection pipeline

1. Resolve the filesystem path before managed access and open the candidate once with read sharing.
2. Validate PE structure and determine the logical end from the security directory when signed.
3. Test the catalogued trailer/footer routes without backward-scanning arbitrary magic bytes.
4. Validate the footer self pointer, protected configuration range, installation-item table, file count, descriptor width, payload ranges, and exact catalog endpoint.
5. If ordinary media fails, test the bounded 96-byte tiny descriptor and require its decompressed inner PE to pass the complete ordinary route.
6. Reconstruct spanned media only from explicitly ordered companions whose aggregate size exactly fills the logical gap.

Marker strings and PE product identity are weak analyzer hints. `Test-AstrumInstallWizard` returns true only after the complete structural route validates.

### Adding format support

Add a catalog route only after a bounded fixture proves a physical difference. Record footer offsets, descriptor widths, condition framing, profile selection, compression, success codes, validation invariants, and a stable fixture hash. Do not branch on application version or choose a profile because parsing “looks plausible.”

A newly assigned field needs a controlled one-option build or a source-backed runtime path, plus a malformed-input test around its range. Runtime effects that influence ARP, scope, elevation, switches, or installed files need VM comparison before projection changes.

### Structural dispatch

Format selection starts at the logical end of the PE without trusting application-owned version resources. The parser removes a validated Authenticode envelope when present, tests the dual-magic and legacy suffix routes, follows the absolute footer pointer, and accepts only a catalog profile whose footer length, self pointer, configuration, installation-item table, file count, and exact catalog endpoint agree.

```text
candidate PE
+-- optional tiny wrapper
|   `-- bounded GZip member must expand to another complete candidate PE
`-- ordinary media
    +-- logical ending before optional certificate
    +-- suffix route: LegacyNoMagic or DualMagic
    +-- footer length: 0xE8 or 0xEC
    +-- twice-validated configuration
    +-- exact installation-item table
    `-- complete file-record chain ending at footer
```

Footer length selects the physical `astrum-1` or `astrum-2` descriptor. Configuration framing then selects `Legacy1`, `Early2`, or `Modern2`. These decisions are compositional: a late 1.x setup can have the dual trailer without becoming a 2.x file format, and an application version resembling a builder release cannot change either route.

## Metadata projection

### Extraction policy

Omitting `-Name` selects every installed payload and any footer-referenced uninstaller whose installed path resolves. The exporter tries the first visible ARP command and then the configured name. It does not gate this copy on `NoUninstallation`, which inspection reports as a separate runtime risk. `-RawEntries` also exports decoded configuration, footer bytes, each descriptor, pre-catalog gaps, wrapper evidence, companion data, and an uninstaller not selected for installed-path output under `_astrum`. The command returns `FileInfo` objects for files written.

Paths are resolved through the shared safe-extraction helper. `<InstallDir>` entries become paths relative to the extraction root. Other known destinations are isolated below `_destinations`. Unresolved expressions go below `_unresolved`. Traversal, rooted output, duplicate unsafe paths, record-count overflow, expanded-byte overflow, malformed GZip, size mismatch, and missing spanned bytes fail at the owning layer.

Interactive `CollisionAction` prompts only after a collision. Internal parser callers use `Rename` so analysis cannot block on a prompt.

## Limits and gaps

### Diagnostics

Raw parser diagnostics are context-neutral. Notable IDs include `Astrum.Arp.Ambiguous`, `Astrum.Scope.Ambiguous`, `Astrum.Arp.Unresolved.*`, `Astrum.Payload.Conditional`, `Astrum.Execution.NestedPayload`, `Astrum.Operation.UnknownCode`, `Astrum.Variable.UnknownCode`, `Astrum.PostInteractive.SemanticsIncomplete`, `Astrum.Silent.UserInformationDialog`, `Astrum.Silent.UserInformationDialogIgnored`, `Astrum.Silent.LicenseAcceptance`, `Astrum.Silent.LegacyRuntimeVersionRequired`, `Astrum.Elevation.CallerRequired`, and `Astrum.Uninstall.Disabled`.

The WinGet layer assigns scenario severity. During manifest update, an incomplete field preserves existing metadata; a proven installer-family mismatch remains blocking. During full analysis, unknown operation semantics, nested execution, unresolved ARP, and disabled-uninstaller risks require review.

### Extraction and integrity model

Default extraction follows installed destination records (independent of physical overlay order). Files under `<InstallDir>` retain their relative path. Other resolved roots are isolated below `_destinations`, unresolved paths below `_unresolved`, and raw configuration, descriptors, gaps, companion data, and unplaced uninstaller content below `_astrum` only when raw mode is requested.

Each GZip record is bounded by its descriptor length. The decompressor validates the member checksum and the parser compares output with the expected size. Stored records copy exactly the declared physical byte count. File records also retain version, language, attributes, installation-item index, condition, and volume offsets, so extraction does not need to guess ownership from a filename.

Spanned 2.x media is interpreted as one virtual byte address space. The parser never searches the filesystem for companions. The caller supplies them in physical order. Their aggregate length must match the logical gap exactly. The parser copies the volumes into a seekable temporary file, adjusts the footer pointers, and validates the reconstructed catalog. The length and structure checks do not authenticate volume identity or order independently. A wrong but same-length volume can survive framing checks until an affected payload is read.

The generated uninstaller is a separate GZip range identified by footer offsets outside the normal file table. If its installed path is not selected, it is available only through raw output. The ordinary payload writer attempts to remove a failed file. The separate uninstaller and raw range writers close their streams, but do not promise the same partial-file cleanup or rollback of earlier outputs.

### Parser limits and gaps

The footer and optional trailer signature are each capped at 1,000 bytes, protected configuration at 4 MiB, decoded strings at 1 MiB, file records at 65,536, and installation groups at 4,096. Selective PE analysis takes at most 32 files and 512 MiB. Public extraction defaults to 65,536 output entries and a 16 GiB shared expanded-byte budget, including raw output where requested.

Malformed input fails at the owning layer. Invalid trailer pointers do not trigger a backward magic scan, checksum failure does not fall through to an unprotected configuration, and an unsafe destination cannot be rescued by replacing path characters. Marker-only native programs, ordinary GZip SFX files, and unrelated PE overlays are rejected before metadata projection.

Supported media covers normal Astrum InstallWizard 1.x and 2.x single-file installers, 1.x and 2.x tiny and tiny-verbose wrappers, explicitly supplied 2.x spanned volumes, stored or GZip payload members, resource files, and certificate tables after the logical payload. Raw extraction exports each file-record header and every bounded pre-catalog range not owned by the configuration or generated uninstaller, which makes compiled dialog and image bytes available without assigning invented UI-resource types. The configuration profiles are observed across `Legacy1` 1.80-1.95.5, `Early2` 2.01.50-2.04.20, and `Modern2` 2.21.20-2.29.50. The exact transition between the latter two remains unknown. File descriptor words 8 and 9 store the high and low `VS_FIXEDFILEINFO` file-version halves when both are not `0xFFFFFFFF`, and word 10 then stores the code page in its high word and language ID in its low word.

| Gap | Current handling | Evidence needed to close it |
| --- | --- | --- |
| Nonzero 1.x shortcut, INI, text, and file-operation tail words | Preserve as `ObservedOperationTail` | One-option controlled 1.x builds plus runtime-path confirmation |
| `Legacy1` and `Early2` option tails | Preserve as bounded opaque option evidence | Paired builder projects or a source-backed runtime table for each profile |
| Nonempty 2.x post-interactive table | Parse framing and preserve records without assigning full semantics | A project that populates the table and an observed runtime effect |
| Typed UI and image resources | Export bounded raw pre-catalog ranges | Resource record grammar from controlled builds or runtime code |
| Astrum 1.x spanned media | Reject because no structural fixture exists | A complete ordered 1.x volume set |
| Releases outside the sampled 1.80 to 2.29.50 window | Accept only if an existing structural route validates. These endpoints are evidence (no version gates) | Structurally distinct media and builder/runtime evidence |

## Performance considerations

### One-pass ownership

`Open-AstrumInstallWizardContainer` returns one context containing trailer, footer, decoded configuration, installation items, file records, and the logical stream. Tiny input expands to a seekable temporary backing file under a uint32-sized output bound. Spanned input uses a temporary reconstructed file. Inspect, probe, and expand close the owned envelope and main stream in `finally`; cleanup of spanned and selective-analysis paths is best effort. PE metadata lookups can reopen the resolved analysis path.

Selective PE analysis materializes only bounded EXE and DLL payloads. Full extraction streams from the logical record ranges. At import the module reads catalog version 1, builds footer-length and generation lookup tables, and validates interactive routes and configuration-profile references. It does not reload the catalog for each package.

## Implementation mapping

- `Modules/Dumplings.Plugins/Plugins/Installer.AstrumInstallWizard/Plugin.psd1` registers the command module. `Installer.AstrumInstallWizard.psd1` names the native probe, inspect, and expand functions.

- `Modules/Dumplings.Plugins/Plugins/Installer.AstrumInstallWizard/Libraries/Installers/AstrumInstallWizard.psm1`: footer, protected configuration, catalog, metadata, ARP, extraction, and generated uninstaller.
- `Modules/Dumplings.Plugins/Plugins/Installer.AstrumInstallWizard/Libraries/Installers/AstrumInstallWizardFormatCatalog.psd1`: immutable generation and configuration-profile descriptors selected from validated structure.
- `Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Libraries/Infrastructure/Archive.psm1`: bounded GZip decompression.
- `Modules/Dumplings.Plugins/Plugins/WinGet.Analysis/Libraries/Infrastructure/InstallerAnalyzer.psm1`: strict structural routing before heuristic generic-EXE candidates.
- `Modules/Dumplings.Plugins/Plugins/WinGet.Analysis/Libraries/WinGet/WinGetAnalysis.psm1`: schema-valid generic-EXE projection.

## Representative fixtures

### Coverage

Coverage is structural. A checked capability means the parser has a bounded implementation and a distinct fixture. It does not mean every custom condition or external child effect is statically knowable.

#### Capability matrix

| Capability | Legacy1 | Early2 | Modern2 |
| --- | --- | --- | --- |
| Normal single-file detection | yes | yes | yes |
| Legacy and dual trailer | yes | dual trailer | dual trailer |
| Tiny and tiny-verbose wrappers | controlled 1.95.5 | shared 2.x route | controlled 2.29.50 |
| Signed logical ending | structural route | structural route | real 2.21.20 fixture |
| Spanned media | no fixture | format capable, no distinct fixture | controlled five-volume fixture |
| Stored payload | yes | yes | yes |
| GZip payload | yes | yes | yes |
| Installation-item groups | yes | yes | yes |
| File version/language words | yes | yes | yes |
| Registry, shortcut, INI, text, file, and interactive framing | yes | yes | yes |
| Record conditions | absent | yes | yes |
| Sparse requirements and policy options | opaque | opaque | yes |
| ARP and variable projection | yes | yes | yes |
| Silent switch | runtime token | documented | documented and VM validated |
| Success code | unresolved | documented `1` | VM-validated `1` |
| Installed-state matrix | selected production media | not run | nine controlled/production variants |

#### Persistent fixtures

| Fixture | Route | Regression purpose |
| --- | --- | --- |
| Astrum builder 1.80 | `Astrum1/LegacySingleFile` | no-magic footer, 60-byte descriptors, 148 files, runtime `/SILENT` token |
| Astrum builder 1.95.5 | `Astrum1/SingleFile` | dual magic on 1.x, 209 files, legacy tiny wrappers |
| Astrum builder 2.01.50 | `Astrum2/SingleFile` + `Early2` | early 2.x conditions with legacy identity |
| Astrum builder 2.21.20 | `Astrum2/SignedSingleFile` + `Modern2` | modern profile discriminator and certificate boundary |
| Astrum builder 2.29.50 | `Astrum2/SingleFile` + `Modern2` | full operations, variables, associations, and two installation items |
| controlled normal/tiny/tiny-verbose | Modern2 | container convergence and installed-state identity |
| controlled spanned set | Modern2 | ordered logical address space and cross-volume GZip |
| controlled option variants | Modern2 | ARP visibility, uninstaller, x64 view, requirements, elevation, license, and dialogs |
| Screen Measurement Pack | Legacy1 plus Modern2 | mixed real generations and stored/GZip combinations |
| BreakAlube PC-GINA | Modern2 | custom variables, exact ARP tuple, nested driver execution, and environment effects |

The historical cross-generation audit examined 46 artifacts including 20 archived builder installers. The committed `Modules/Dumplings.Plugins/Tests/Installers/AstrumInstallWizard.Tests.ps1` checks selected points and controlled layouts, including an exact hash for the payload crossing spanned volumes. It does not rerun the entire research sweep.

#### Remaining limits

| Gap | Current handling | Evidence needed |
| --- | --- | --- |
| Nonzero 1.x operation-tail words | retain `ObservedOperationTail` | one-option controlled 1.x builds plus runtime-path confirmation |
| Legacy1 and Early2 option tails | retain bounded `OptionBlockEvidence` | paired projects or source-backed runtime tables for each profile |
| Nonempty 2.x post-interactive records | parse framing and emit incomplete-semantics diagnostic | populated project plus observed runtime effect |
| Typed dialog and image resources | export bounded pre-catalog ranges | record grammar from controlled builds or runtime code |
| Astrum 1.x spanned media | reject | one complete ordered 1.x volume set |
| Early2 User Information behavior | retain documented interactive-only result | VM installation of a controlled Early2 dialog fixture |
| Releases before 1.80 or after 2.29.50 | accept only when an existing route validates exactly | structurally distinct builder/runtime media |
| Dynamic variables and external DLL effects | preserve source records and unresolved fields | source inspection or VM validation for the exact artifact |

These limits protect WinGet matching. Unknown bytes are not converted into ProductCode, scope, elevation, switch, or installed-file claims.

#### Validation expectations

A footer or catalog change needs valid, truncated, overlapping, and oversized cases. A configuration-field change needs a controlled builder diff and a fixture from every profile it claims to support. An ARP, scope, elevation, or switch change needs installed-state evidence when runtime context affects the result. Extraction changes need stored, GZip, signed, tiny, spanned, collision, traversal, and aggregate-limit coverage.

### Cross-generation audit

All 46 cached artifacts, representing 41 unique hashes and including 20 archived builder installers dated 2001 through 2012, parse under the catalog-selected generation. Archive-date to release-date mapping from the published version history anchors the observed ranges with interior points: `Legacy1` at 1.80, 1.8x, 1.9x, 1.95.3-4, and 1.95.5 media; `Early2` at 2.01.50, 2.02.50, and 2.04.20 media; `Modern2` at 2.21.20, 2.22.30, 2.23.20, 2.24.00, 2.29.00, and 2.29.50 media. The `/ACCEPTLICENSE` runtime token appears in exactly the `Modern2` option tables and in none of the `Early2` tables, independently corroborating the profile boundary, which therefore stays bounded between 2.04.20 and 2.21.20. The paired `.ai2` builder projects are readable XML, and a one-option-per-fixture diff confirms that every decoded `Modern2` option value moves exactly with its project setting. Project files that request out-of-range dropdown values compile to the builder's clamped defaults and discard the requested values, so decoded requirements can legitimately differ from project intent. The parser reports the compiled values, which live installation behavior enforces.

### Fixtures

- Controlled Astrum 2.29.50 project: independent application and ARP names, version, publisher, install directory, stored payload, generated uninstaller, and nested execution record.
- Controlled 1.95.5 and 2.29.50 `/tiny` and `/tinyverbose` variants: 96-byte descriptor and GZip-compressed complete inner installer.
- Controlled five-part spanning project: a 2 MiB incompressible payload crossing the main EXE and four companion volumes.
- Controlled resource-file project: a literal `<ResourceDir>\Resource.txt` record proving that builder Resource files use the ordinary payload catalog and extraction path.
- Controlled variable-length requirement project: Windows 98 plus Windows Server 2003, 32-bpp display, Java 1.4.2, and .NET Framework 4.0 Client selectors; a second Java-plus-require-admin build verifies dynamic option anchoring.
- Astrum InstallWizard 1.80 builder installer, SHA256 `71D6C6361D2B069E7B28AC9B460FD47A4AF71C07A5A82D2B0349623D9F0636A0`: no trailer magic, `0xE8` footer, 60-byte file descriptors, and 148 payload records.
- Astrum InstallWizard 1.95.5 builder installer, SHA256 `1245412FFA57761A988D7881062ACE262EB9C9F2BA028F55544CDB24423C6F7C`: late 1.x magic-bearing suffix and 209 payload records.
- Astrum InstallWizard 2.01.50 builder installer, SHA256 `DA0D51CE828C3AC56248725E4130D641F306921AF850E8522340928A4B1F3EB6`: `Early2` configuration and 157 payload records.
- Astrum InstallWizard 2.21.20 builder installer, SHA256 `E03460739CD74A76C23038B5DA33074E3FF0D436E729D8ADEE4C27DE53C91FA1`: `Modern2` configuration and Authenticode-after-payload route.
- Astrum InstallWizard 2.29.50 builder installer, SHA256 `657A8F9CC933A5E11378F65378FE55347A45781948D300A12FE0FD41256C2F8A`: 124 payload records and two installation-item groups.
- BreakAlube PC-GINA 1.0.1.5, SHA256 `9024FD2F27A0B2192B44A00A66FB2BFA37E5309DA3645194E9FC6F1D1E158600`: application, nested driver installer, manuals, a literal `Nowhere` variable, and an empty Registry/HKEY_CLASSES_ROOT lookup whose compiled fallback completes the localized ARP template.
