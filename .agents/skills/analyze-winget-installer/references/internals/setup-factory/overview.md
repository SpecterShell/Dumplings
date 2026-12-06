# Setup Factory internals

This reference describes the Indigo Rose Setup Factory structures consumed by Dumplings. Use the [Setup Factory workflow](../../families/setup-factory/workflow.md) for package analysis and WinGet manifest authoring.

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

### Current structural routes

| Route | Verified releases | Physical form | Metadata route | Installed payload route |
| --- | --- | --- | --- | --- |
| `MultiFile31` | 3.1.0 | MZ/NE launcher plus `IRDATA.IRD` and companion files | `irdat-v3.1` | independent Crusher LH5 extended streams |
| `Classic4` | 4.x and one observed early 5.x runtime | seven-byte overlay signature with count in byte 7 | `irdat-v4` | PKWARE records |
| `Legacy5` | 5.x | eight-byte signature, 32-bit count, 16-byte names | `irdat-v5` | PKWARE records |
| `Legacy6` | 6.x | eight-byte signature, 32-bit count, 260-byte names | `irdat-v6` | PKWARE records |
| `Modern7` | 7.x | signature, optional header byte, transformed runtime, 260-byte names | `irdat-v7` | PKWARE records |
| `Modern8Plus` | 8.x-10.x | doubled signature, transformed runtime, optional Lua runtime, 264-byte names | `irdat-v8-plus` | LZMA, LZMA2, or PKWARE records |

`SetupFactoryFormatCatalog.psd1` stores these physical routes. The `setup-factory-8-plus` descriptor covers the catalogued 8.x-10.x layout. The latest listed runtime fixture is 10.2.0.0. The profile name does not establish support for later releases or other build options.

### Architecture

#### Builder, runtime, and media

Setup Factory Builder compiles product identity, destination rules, files, registry operations, shortcuts, uninstall policy, prerequisites, conditions, and runtime actions into distributable setup media. The project source is not required for static analysis because each supported generation includes a compiled project catalog.

```text
builder project
  |
  +-- serialize project metadata and policy
  +-- assign installed-file records
  +-- compress bootstrap and application payloads
  +-- include setup and uninstall runtimes
  `-- emit multi-file media or one PE overlay
       |
       `-- distributed installer
```

Version 3.1 emits a directory of related files. The 16-bit `SETUP.EXE` locates `IRDATA.IRD`, expands `IRDATA.DAT` and `IRSETUP.EXE`, and lets the runtime read the independent payload files named by the installed-file table. Versions 4-10 link a Win32 launcher and append the runtime, compiled project, resources, prerequisites, and payload streams to the PE.

#### Physical and logical identity

A physical SF3.1 bootstrap member is identified by its offset and name inside `IRDATA.IRD`. A physical companion stream is identified by a filename in the media directory. The corresponding installed file is identified by the logical name in one `IRDATA.DAT` record. The media filename and installed filename are separate values.

For SF4-10, an outer catalog entry identifies bootstrap bytes such as `irsetup.dat`. Installed application payloads are described by a second generation-specific table inside `irsetup.dat` and physically follow the outer catalog and prerequisites. Outer catalog order cannot be treated as the installed file list.

#### Configuration domains

| Domain | Representative evidence | Static confidence |
| --- | --- | --- |
| Format identity | launcher type, exact header, record bounds, embedded runtime | High |
| Product identity | product, version, company, and session variables | High when literal and structurally owned |
| Installed files | logical destination, source member, sizes, CRC, policy | High for supported records |
| Uninstall behavior | built-in uninstall objects and exact uninstall registry writes | High when enabled and literal |
| Scope | registry hive, install path, and compiled action roots | High when one unconditional route exists |
| Silent behavior | generation capability and modern `CProjectData` gate | High for supported routes |
| Custom actions | registry, INI, execution, service, reboot, DLL, and Lua records | High only for literal decoded operands |
| Runtime state | component selection, host values, external calls, and user input | Unresolved without scenario or VM evidence |

#### Identity domains

Do not conflate the outer launcher version, embedded runtime version, project format version, application version, and uninstall key.

- SF3.1 `IRDATA.DAT` stores its project format as 3.1.0 and stores a product name, but the verified record does not contain a separate application version or publisher.
- SF4-10 outer PE version resources can be replaced by the project.
- The embedded `irsetup.exe` version is stronger release evidence but remains subordinate to structural routing.
- Product version and publisher come from generation-specific project records or session variables.
- ProductCode is the exact visible uninstall-key identity; it is never the builder version, setup filename, or embedded runtime name.

#### Scope, registry identity, and architecture

Scope is inferred from compiled registry roots and deterministic destination policy only when they agree. A requested execution level can support the conclusion but does not replace registry evidence. HKCU and HKLM uninstall entries remain distinct. A mixed or conditional set of writes produces alternatives or an unresolved scope. The parser does not guess a single value.

Setup Factory 3.1 is a 16-bit Windows 3.x product and has no Windows Apps & Features registry contract. Its archived builder media uses a fixed absolute destination. Later setup runtimes are Win32 executables, so payload architecture must come from installed PE files and never from the setup stub.

#### Execution boundaries

Static parsing stops at effects whose result depends on code or target state. The parser records the action and unresolved fields when it encounters an external DLL, child executable, runtime registry read, dynamic Lua expression, unresolved condition, or user-selected component.

No parser operation runs a setup runtime, generated uninstaller, extracted payload, prerequisite, Lua script, or child command.

#### Trust boundaries

Every offset, size, count, name, path, compressed stream, and checksum comes from an untrusted file. The parser validates the complete route before returning family identity. It bounds allocations and expansion, checks CRC ownership per format, resolves extraction paths below the destination, rejects duplicates or applies the requested collision policy, and restores caller-owned stream positions.

Authenticode can establish integrity for the signed PE range but does not validate appended paths or prove installation behavior. A valid embedded runtime does not make malformed project records acceptable.

### Format history

#### Product generations

Setup Factory release identity and archive format are separate facts. A project can replace the outer launcher's version resource, and releases 8 through 10 use the same observed doubled-signature container. Parser dispatch therefore uses structural profiles; trusted PE version information is supplemental release evidence.

| Profile | Observed releases | Outer header | Outer extraction | `irsetup.dat` metadata |
| --- | --- | --- | --- | --- |
| `MultiFile31` | 3.1.0 | 16-bit MZ/NE launcher plus Crusher ARQ archive and companion streams | Supported | Product and installed-file records supported; version, publisher, scope, and Windows ARP are absent from the verified record |
| `Classic4` | 4.x and one early 5.x runtime | Seven-byte magic; byte 7 is the entry count | Supported | Global settings, built-in uninstall, registry, and files supported; absent product fields remain unresolved |
| `Legacy5` | 5.x | Eight-byte magic; `uint32` entry count; 16-byte names | Supported | Product, built-in uninstall, registry framing, and condition framing supported; runtime-dependent conditions remain unresolved |
| `Legacy6` | 6.x | Eight-byte magic; `uint32` entry count; 260-byte names | Supported | Product and built-in uninstall supported; custom actions partial |
| `Modern7` | 7.x | Eight-byte magic; optional extra byte; transformed runtime; 260-byte names | Supported | Supported |
| `Modern8Plus` | 8.x through 10.x | Doubled magic; transformed runtime; optional Lua runtime; 264-byte names | Supported | Supported |

Setup Factory 3.1 is distributed as multi-file media (unlike the later single-file PE overlay). The archived `suf310.zip` contains `SETUP.EXE`, `IRDATA.IRD`, `W31ENG.*`, compressed builder files, and support DLLs. The parser accepts `SETUP.EXE` with its sibling media or `IRDATA.IRD` directly, validates the Crusher catalog, decodes `IRDATA.DAT`, and maps its installed-file records to the companion streams.

#### Embedded runtime release identity

Every supported single-file generation contains one outer-catalog entry named `irsetup.exe`. Decoding the catalog record, reversing the 2,000-byte XOR transform where applicable, and reading that PE's version resource provides stronger release evidence than the outer launcher because projects can replace the launcher's product identity. Release evidence remains subordinate to structural dispatch: a trusted runtime that conflicts with the validated overlay profile produces a diagnostic and never changes the record reader.

| Release media | Embedded product name | Embedded original filename | Observed embedded version |
| --- | --- | --- | --- |
| 4.0 | `Indigo Rose Corporation Setup` | `irsetup.exe` or `setup.exe` | 4.0.0.1 and 4.0.0.8 |
| 5.0 | `Setup Factory 5.0 Runtime Module setup32` | `setup32.exe` | 5.0.0.3 and 5.0.1.6 |
| 6.0 | `Setup Factory 6.0 Runtime Module` | `SUF60Runtime.exe` | 6.0.1.2 and 6.0.1.4 |
| 7.0 | `Setup Factory 7.0 Runtime` | `suf70_rt.exe` | 7.0.1.0 through 7.0.6.1 |
| 8.0 | `Setup Factory 8.0 Runtime` | `suf80_rt.exe` | 8.1.1008.0 |
| 9.x | `Setup Factory Runtime` | `suf_rt.exe` | 9.0.3.0 through 9.5.3.0 |
| 10.x | `Setup Factory Runtime` | `suf_rt.exe` | 10.2.0.0 |

The parser requires a numeric four-part runtime version and a compatible product-name/original-filename pair from the format catalog before treating the embedded identity as trusted. Missing or customized version resources remain nonblocking release-evidence diagnostics because the catalog can still prove the installer family and structural route.

## Binary structure

[Container layouts and record framing](binary-format.md#binary-structure).

## Detection invariants

[Structural detection rules](parser-implementation.md#detection-route).

## Metadata projection

[Field sources and runtime evidence](metadata-model.md#metadata-projection).

## Bounds and malformed input

[Validation and extraction limits](parser-implementation.md#validation-and-bounds).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](parser-implementation.md#remaining-gaps).

## Implementation mapping

[Plugin files and implementation entry points](parser-implementation.md#implementation-mapping).

## Representative fixtures

[Fixture coverage and regression evidence](parser-implementation.md#coverage).

## Source references

- [Indigo Rose Setup Factory](https://www.indigorose.com/products/setup-factory/)
- [Setup Factory command-line options](https://www.indigorose.com/docs/suf/program_reference_command_line_options.htm)
- [Setup Factory release notes](https://www.indigorose.com/customers/release_notes/suf-release-notes.html)
- [Internet Archive captures of the official Setup Factory trial](https://web.archive.org/web/*/http://www.indigorose.com/files/setup-factory-trial.exe)
- [Lhasa LH5 decoder](https://github.com/fragglet/lhasa)
- [sfextract](https://github.com/CybercentreCanada/sfextract)
- [SFUnpacker](https://github.com/Puyodead1/SFUnpacker)
- [defactory](https://codeberg.org/CYBERDEV/defactory)
- [zlib blast](https://github.com/madler/zlib/tree/develop/contrib/blast)
