# CreateInstall architecture

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Container stack

```text
Win32 PE setup
+-- PE headers and resources
+-- .gentee section
|   +-- Gentee runtime image                         RuntimeSize bytes
|   `-- compiled GE project                         stored or LZGE packed
+-- optional Authenticode certificate table
`-- optional GEA archive
    +-- fixed header and volume metadata
    +-- compressed catalog
    +-- ordinary file block region
    `-- moved file block region
```

The `.gentee` program and GEA archive evolve independently. A project with no packaged files can contain a valid compiled GE program and no GEA archive.

## Parsing behavior

### Layer model

```text
CreateInstall setup executable
+-- PE image
|   +-- native setup loader and runtime
|   +-- version resources and application manifest
|   `-- .gentee section
|       +-- Gentee runtime image
|       `-- compiled GE 4 project program
+-- optional GEA archive
|   +-- volume header and catalog
|   +-- file descriptors and inherited descriptor state
|   `-- stored, LZGE, or Gentee PPMd-I block streams
`-- optional companion GEA volumes
    `-- continuation bodies selected by the main volume pattern
```

Physical adjacency and execution ownership are separate. The native launcher owns process startup and UI. The compiled GE program owns setup decisions, registry operations, file selection, child execution, and generated-uninstaller behavior. The GEA archive supplies bytes but does not decide which files are installed. A nested MSI or EXE remains a child payload whose metadata and switches must be analyzed separately.

### Compile-time and runtime state

`MAINVAR` contains generated project variables such as product identity, installation path, uninstaller path, URLs, and the silent parameter. Other `g_list` tables hold records for files, registry values, shortcuts, downloads, tasks, INI changes, and related operations. Direct GE calls connect those tables to linked runtime routines.

Runtime state includes OS and architecture probes, existing files and registry values, prerequisite results, user choices, language-dependent strings, downloaded content, external DLL results, and values assigned by earlier operations. The parser resolves deterministic project values and retains runtime-dependent expressions as evidence. It never substitutes state from the analysis host.

### Ownership rules

Use the compiled program as the authority for switches, operation routing, and deterministic registry effects. Use GEA only for physical file bytes and archive metadata. Use PE resources only as fallback identity or elevation evidence. Use VM evidence when an `@function`, external call, previous-machine state, or user choice decides behavior.

Do not derive application architecture from the native setup stub. CreateInstall builder media commonly uses an x86 launcher while installing x86, x64, or mixed payloads. The parser selectively extracts source-selected application binaries and passes those files to PE architecture and dependency analysis.

### Format history

#### Independent route axes

CreateInstall did not evolve as one monolithic file version. Parser dispatch is compositional: the GE program route, GEA width, install-group call shape, Add/Remove routine, and optional operation modules are classified independently. A product version is regression evidence and must not override validated structure.

| Axis | Verified routes | Selection evidence |
| --- | --- | --- |
| Compiled program | `GE4Launcher` | launcher header, GE header version, complete object table, and referenced `MAINVAR` |
| Payload archive | absent, `GEA1`, `GEA2` | validated GEA header and size-field width |
| Install groups | `Direct5`, `Extended6` | target routine parameter count and source-backed list shape |
| Add/Remove | absent, `Legacy3`, `Scoped4`, `Policy4`, `Extended5` | registry-path routine fingerprint, value-name set, argument count, and direct calls |
| Operations | catalog entries such as `RunMsi11`, `RegistryList5`, and `DownloadList8` | parameter count, literal fingerprint, imports, call graph, and list schema |

#### Observed chronology

| Builder evidence | Program | Archive | Install group | Add/Remove |
| --- | --- | --- | --- | --- |
| 5.9.0 | GE 4 | GEA1 | `Direct5` | `Legacy3` |
| 5.19.1 through 6.3.3 | GE 4 | GEA1 | `Extended6` | `Legacy3` |
| 6.4.0 through 7.0.19 | GE 4 | GEA1 | `Extended6` | `Scoped4` |
| 7.0.26 through 7.1.3 | GE 4 | GEA1 | `Extended6` | `Policy4` |
| 7.1.7 through 7.4.0 | GE 4 | GEA1 | `Extended6` | `Extended5` |
| 8.0.1 through 8.11.2 | GE 4 | GEA2 | `Extended6` | `Extended5` |

The available artifacts bound transitions but do not prove the first release that shipped each format. For example, the archive width changed after 7.4.0 and no later than 8.0.1. A future artifact is accepted only when one existing structural route validates completely or a new catalog descriptor is added.

#### Silent behavior history

The compiled `MAINVAR.silentpar` value is authoritative. The official 5.9.0 builder installer has an empty value and is projected as interactive-only. Every cached official builder installer from 5.19.1 through 8.11.2 has `-silent`. This is an observed corpus boundary (never a hard-coded version rule): a package author can configure a different value or leave it empty in any supported generation.

The unsupported `-s` form was tested against controlled current media and displayed the normal wizard. Never normalize a compiled switch to a familiar spelling.

#### Operation availability

The linked module set changes with project features and builder generation. Copy, download, cabinet, INI set/format, service, directory, delete, rename, attribute, and replace support appears in the cached 5.9.0 media. Scheduled tasks, 7z, and ZIP appear by 5.19.1. INI line insertion appears by 6.0.0, text insertion and deletion by 6.2.1, and INI-key deletion by 6.4.0.

These ranges describe linked capability in the sampled builders. The parser reports an operation only when the compiled program contains the matching call route; a routine present in dead code is not proof that the project schedules it.

#### Predecessor boundary

The Gentee Installer artifacts named `ci2000.exe`, `setupgen.exe`, and `sgpro.exe` are negative fixtures. Shared publisher strings, Gentee code, or an installer purpose do not bridge the structural gap. Supporting them requires a separate family and format model without weakening CreateInstall detection.

## Metadata projection

### Setup and uninstaller relationship

CreateInstall's generated uninstaller reuses the same launcher and GE program architecture. A VM-generated uninstaller was accepted by the parser as a valid no-GEA CreateInstall artifact. Its project program replays removal operations and reads the installation log. It does not need a packaged application archive.

This relationship explains why archive presence cannot be a detection requirement. A setup can also omit packaged files while performing downloads, registry changes, generated-file work, or child execution entirely from the compiled program.

## Limits and gaps

### Product boundary

CreateInstall is a native Windows setup runtime generated from a CreateInstall project and linked Gentee modules. Distributed media does not contain the original authoring project as a document. The compiler writes project values and generated operation calls into a serialized GE 4 program, links the Gentee runtime into a PE section, and optionally appends a GEA archive containing packaged files.

The earlier products distributed as `ci2000.exe`, `setupgen.exe`, and `sgpro.exe` use a different Gentee Installer runtime. They have no supported CreateInstall GE4-plus-MAINVAR structure and are not early CreateInstall routes.

The sampled CreateInstall releases spanning 5.9.0 to 8.11.2 use a Win32 PE launcher, a Gentee 4 compiled project, and an optional GEA archive. The archived `ci2000.exe`, `setupgen.exe`, and `sgpro.exe` artifacts belong to the earlier Gentee Installer product. They contain neither the verified GE4 launcher contract nor a GEA payload and are deliberately rejected without assigning a speculative CreateInstall route.

Builder release labels are regression evidence. Runtime dispatch uses independent structural profiles from `CreateInstallFormatCatalog.psd1`: GE program version, GEA major version, Add/Remove routine structure, install-group routine signature, and operation-list shape.
