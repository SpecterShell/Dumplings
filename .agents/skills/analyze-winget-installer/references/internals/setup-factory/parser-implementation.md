# Setup Factory parser implementation

See the [family overview](overview.md) for supported formats and source references.

## Parsing behavior

### Detection route

`Test-SetupFactory` accepts a 3.1 `SETUP.EXE` only with a valid MZ/NE launcher, the expected companion references, and valid sibling `IRDATA.IRD` media. A directly supplied `IRDATA.IRD` may omit the launcher. The Crusher catalog must contain exactly one `IRDATA.DAT` and one `IRSETUP.EXE`, and its project metadata must parse. SF4-10 detection requires a valid PE overlay boundary, exact generation signature, complete outer catalog framing, and a supported profile.

The parser does not scan arbitrary strings to establish family identity. Product names, runtime names, and signature-like bytes are hints until the physical route validates.

The registry probe returns a mismatch when no route is recognized and lets malformed recognized media errors propagate. The Boolean `Test-SetupFactory` helper instead returns false when its probe fails. For SF4-10, recognition alone does not validate every project table or payload CRC.

## Limits and gaps

### Validation and bounds

Detection requires a valid PE overlay boundary, the generation signature at that exact boundary, a structurally valid generation-specific catalog, bounded entry counts, fixed-width names, valid size fields, and records that remain inside the file. Marker strings elsewhere in the PE are only analyzer hints.

The parser caps catalog counts at 100,000 and bounds each decoded file to 1 GiB. The default extraction output budget is 16 GiB, adjustable with `MaximumExpandedBytes`; the 3.1 catalog has its own fixed 16 GiB declared expansion checks. It validates sizes, truncation, decoder-specific framing, and applicable CRCs. The SF4-10 readers compare CRCs when the record supplies a nonzero value.

Prior validation notes dated 2026-09-13 report byte-exact extraction and a matching `Parser Probe3.2.1` ARP key for a controlled 7.0.6.1 build, and a matching visible HKLM `OutCALL2.0` entry after an OutCALL 2.0 install using `/S`. The notes point to local artifacts under `Sandbox/Evidence/ParserValidation-20260912` that are not available in this checkout. These are historical observations for those runs. The current tests assert static parsing and extraction; they do not test VM behavior.

### Decoder boundaries

The SF3.1 C# decoder has separate entry points for ARQ method 2 and companion-file streams. Both restore the source stream position, enforce exact packed ranges and expanded lengths, and reject malformed canonical Huffman tables or invalid back-references. The parser validates packed ARQ CRCs before decoding and expanded companion CRCs after decoding.

SF4-7 PKWARE streams use the bounded `PkwareBlast` decoder. LZMA and LZMA2 use shared managed archive infrastructure. A compression marker or plausible stream prefix cannot override the selected structural profile.

### Extraction safety

Output paths are resolved beneath the destination via the shared extraction target helper. The facade defaults to `Prompt`, which appears only after a collision. Registry extraction defaults to `Rename` and rejects `Prompt`. SF3.1 writes a scratch file and publishes it after decoding and validation so an existing target remains intact on a byte-limit failure. SF4-10 decodes and validates each selected entry into a bounded byte array before writing the target directly.

Extraction defaults to installed files. `RawEntries` selects bootstrap records and, on later media, separately framed bundled prerequisites when their catalog is complete. Without a destination, extraction creates a temporary directory. The parser and registry return `FileInfo` objects; the public facade returns their full path strings.

A missing SF3.1 companion makes `CanExpand` false and `CanExpandPartial` true when other records remain present. Selecting the missing entry throws. The parser never substitutes a similarly named file or searches outside the media directory.

### Diagnostics

Raw parser results contain context-neutral structured diagnostics. The workflow assigns levels based on detection, full analysis, manifest authoring, manifest update, or extraction. Missing payloads affect extraction evidence. Dynamic actions affect only fields named in their diagnostic. A structurally proven family with incomplete metadata remains a successful parse; a malformed container or CRC is invalid input.

## Performance considerations

### Parse-once behavior

`Get-SetupFactoryInfo` catalogs the media without expanding the installed payload. SF3.1 decodes `IRDATA.DAT` and maps its records to sibling files. SF4-10 reads `irsetup.dat` once for the project and separately decodes the embedded runtime under a 64 MiB limit for release evidence.

After catalog discovery, selective extraction seeks to the bounded ranges of matching records. SF3.1 streams file output, while SF4-10 buffers one decoded entry at a time. Neither path needs to load the whole installer.

## Implementation mapping

The GPL `SetupFactory.psm1` imports three internal modules locally. `SetupFactoryProject.psm1` decodes project, registry, and installed-file records. `SetupFactoryActions.psm1` interprets action tables and owns their record-reader dispatch. `SetupFactoryContainer.psm1` handles outer media, compressed payloads, and the classic 3.1 route. The managed SF6 file-record reader handles primitive fields and advances the record cursor. The project module retains the record semantics.

- `Modules/Dumplings.Plugins/Plugins/Installer.SetupFactory/Libraries/Installers/SetupFactory.psm1`
- `Modules/Dumplings.Plugins/Plugins/Installer.SetupFactory/Libraries/Installers/SetupFactoryFormatCatalog.psd1`
- `Modules/Dumplings.Plugins/Plugins/Installer.SetupFactory/Source/Managed/SetupFactory/CrusherLh5Decoder.cs`
- `Modules/Dumplings.Plugins/Plugins/Installer.SetupFactory/Source/Managed/SetupFactory/PkwareBlast.cs`
- `Modules/Dumplings.Plugins/Plugins/Installer.SetupFactory/Source/Managed/SetupFactory/SetupFactory6RecordReader.cs`
- `Modules/Dumplings.Plugins/Plugins/Installer.SetupFactory/Libraries/Installers/SetupFactory.psm1`

Select `Installer.SetupFactory` in `Preset.yaml` for both the public helpers and the `setup-factory` pipeline registration. Its descriptor runs parser commands in private runspaces and returns objects directly. The runspaces do not provide process isolation.

## Representative fixtures

### Coverage

#### Capability matrix

| Capability | MultiFile31 | Classic4 | Legacy5 | Legacy6 | Modern7 | Modern8Plus |
| --- | --- | --- | --- | --- | --- | --- |
| Structural detection | Yes | Yes | Yes | Yes | Yes | Yes |
| Bootstrap catalog | Yes | Yes | Yes | Yes | Yes | Yes |
| Installed payload catalog | Yes | Yes | Yes | Yes | Yes | Yes |
| Installed payload extraction | Yes | Yes | Yes | Yes | Yes | Yes |
| Raw bootstrap extraction | Yes | Yes | Yes | Yes | Yes | Yes |
| Product name | Yes | Partial | Yes | Yes | Yes | Yes |
| Product version and publisher | Not present in verified record | Unresolved unless another exact record proves them | Yes | Yes | Yes | Yes |
| ProductCode and ARP | Not applicable to verified Windows 3.1 route | Built-in or literal registry evidence | Built-in or literal registry evidence | Built-in or literal registry evidence | Built-in or literal registry evidence | Built-in or literal registry evidence |
| Silent capability | Interactive-only | Interactive-only | Interactive-only | /S supported | Compiled gate | Compiled gate |
| Registry and associations | No supported record in verified media | Typed records | Typed records | Action records | Literal Lua evidence | Literal Lua evidence |
| Prerequisites | No structured route verified | No structured route verified | No structured route verified | No structured route verified | Supported where represented | Supported where represented |
| Embedded runtime release evidence | Structured IRSETUP.EXE catalog identity; no trusted runtime version | Yes | Yes | Yes | Yes | Yes |

This matrix describes implemented routes. Real and synthetic assertions are listed below. A supported generation does not imply that every project option or builder release has been verified.

#### Remaining gaps

Setup Factory 4 outer records, installed files, per-file overwrite and shortcut policy, true-file-version comparison, OS and package predicates, font and ActiveX registration, storage mode, global settings, built-in uninstall identity, registry writes, and source-backed INI records are supported. Its decoded global format has no later product version, publisher, or default installation-directory fields, so those values remain unresolved unless another exact structured record establishes them. Separate execution and text-file records are not yet projected as system effects, and version 4 INI action codes other than the observed Set Value route remain unnamed.

Setup Factory 5 and 6 product and built-in uninstall metadata are supported. Version 5 `CRegistryData`, `CExecuteData`, `CFileOpData`, `CINIData`, `CVarRegistry`, OS and language predicates, package selectors, and complete `CConditionData` framing are decoded. Version 6 has a complete source-backed action-ID catalog, exact operands for manifest-relevant execution, assignment, registry, shortcut, reboot, dialog, and external-code actions, condition states, and grouped effect evidence. Version 5 condition outcomes remain scenario-dependent, and observed tail policy members without runtime-backed semantics are preserved unnamed. Setup Factory 6 comparisons, arithmetic, host state, loop execution, jumps, and catalog-only action operands remain unresolved. The version 6 startup-default value for `%SilentMode%` is not projected, and startup assignments can still override `/S`, so these effects require controlled builder evidence or VM validation when they affect ARP identity, associations, scope, or unattended behavior.

Setup Factory 3.1 multi-file media is supported for structural detection, product identity, installed-file catalogs, selected or complete installed-file extraction, raw ARQ extraction, packed and expanded CRC validation, missing-companion diagnostics, and interactive-only installability. Unknown policy bytes in its installed-file records remain preserved without assigned semantics. The verified metadata does not contain a separate application version, publisher, Windows scope, or Apps & Features identity.

Full modern Lua control flow, conditional Lua actions, arbitrary external DLL effects, service execution semantics, scheduled operations, and modern standard shortcut action tables are not yet interpreted. Setup Factory 6 exposes external executable paths and arguments, shortcut records, service action identities, reboot actions, and DLL call operands, but it does not execute those actions or infer their target-machine results. Modern per-file shortcut fields and literal registry calls are exposed as evidence, but a custom action can still supersede them. Use VM evidence when any of these affect manifest fields or installability.

The optional Modern8Plus Lua discriminator and reserved fields are based on stable observed layouts from 8.1.1008.0, 9.0.3.0, 9.0.4.0, 9.1.1.0, 9.2.0.0, 9.5.1.0, and 10.2.0.0 builder media. Future media that violates those invariants must be rejected and added as a new structural profile; do not force it through the current route.

#### Representative fixtures

The focused tests cover Setup Factory 3.1, 4.0, 5.0, 6.0.1.2, 6.0.1.4, 7.0.1, 7.0.3, 7.0.6.1, 8.1.1008.0, 9.0.3, 9.0.4, 9.1.1, 9.2.0, 9.5.1, and 10.2.0 media plus current package installers. Historical builders are cached outside Git under `Dumplings-TestFixtures`. Malformed and decoder-edge fixtures use Pester's temporary directory.
