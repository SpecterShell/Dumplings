# InstallBuilder architecture

See the [family overview](overview.md) for supported formats and source references.

## Parsing behavior

### Builder, launcher, and installed application

InstallBuilder is a cross-platform installer builder. A Windows output contains a native launcher and a serialized project, but the files installed by that launcher may be native Windows binaries, Java applications, .NET applications, scripts, or nested installers. The launcher architecture and branding identify the setup runtime and may differ from the installed application.

```text
builder project
+-- project XML
+-- source directory trees
+-- optional runtime and prerequisite inputs
`-- platform-specific build settings
              |
              v
Windows setup executable
+-- launcher and Tcl runtime
+-- compiled project in Metakit
+-- application payload in Metakit or CookFS
`-- optional signature and project-specific resources
              |
              v
installed state
+-- selected files and generated uninstaller
+-- built-in or custom ARP registration
+-- registry and file associations
+-- shortcuts and persistent system effects
`-- effects of scripts, downloads, and child processes
```

The parser reads the setup executable as data. It does not load the PE, mount TclKit, execute Tcl, invoke the installer, or run extracted children.

### Product lineage and editions

The Windows family has appeared as BitRock InstallBuilder, VMware InstallBuilder, InstallBuilder, and Backstaff InstallBuilder. Professional, Enterprise, Qt, and other builder editions can emit the same physical routes. Branding and edition strings identify the producer; they are never dispatch keys.

Third-party packages often replace outer PE version resources with application identity. Some builder installers retain a producer version, but that value can differ from the runtime template or project schema. Report each identity separately when available:

| Identity | Typical source | Meaning |
| --- | --- | --- |
| Package identity | `shortName`, `fullName`, `version`, and `vendor` in `project.xml` | Product being installed |
| Project schema | `projectSchemaVersion` | XML vocabulary expected by the builder project |
| Launcher identity | PE version resource and machine type | Compiled setup stub, which projects may customize |
| Structural generation | Metakit-only or CookFS2 records | Parser route selected from bytes |
| Product branding | Builder strings, runtime files, and project content | Secondary producer evidence |

Do not infer an exact builder patch version from the package version, schema value, or one marketing name.

### Configuration domains

`project.xml` mixes fields with different evaluation times. Treating them as one flat dictionary causes incorrect metadata.

| Domain | Examples | Static treatment |
| --- | --- | --- |
| Identity | `fullName`, `version`, `vendor` | Resolve deterministic substitutions; null unresolved values |
| Project defaults | `createUninstaller`, `createWindowsARPEntry`, `requestedExecutionLevel` | Apply documented defaults when omitted |
| Parameters | `directoryParameter`, `cliOptionName`, configured value/default | Use configured default evidence and retain runtime mutability |
| Components and folders | selection, platform list, destination, rules | Three-valued default-selection projection |
| Actions | registry, execution, services, environment, ACL, associations | Preserve phase, order, conditions, and scalar arguments |
| Runtime state | host files, registry, Windows version, user input, script output | Return unknown unless explicitly supplied by trusted evidence |

### Format history

#### Route selection principle

InstallBuilder marketing releases, project schema versions, and physical container generations do not have a one-to-one relationship. Select `LegacyMetakit` or `CookFS2` from validated records. Use release history only to constrain feature interpretation and fixture coverage.

#### Verified chronology

| Version or boundary | Verified observation | Parser consequence |
| --- | --- | --- |
| 3.6.0 and 3.7.0 | PE/TclKit with Metakit project and payload; no `CFS0002`; project schema 1.2 | `LegacyMetakit` route with stored and zlib `contents:B` extraction |
| Recovered 4.5.3 | Same Metakit-only physical route with a larger VFS and later project vocabulary | No separate container route |
| JXplorer 3.3.1.2 package | CookFS2 with stored and Deflate pages; package version is unrelated to builder release | Third-party proof of CookFS2 and CRC32 page records |
| 7.2.5 builder | CookFS2 with source-backed LZMA record | `CookFS2` route; no new footer or index parser |
| 8.2.0 Enterprise | Two valid Metakit VFS databases plus CookFS2/LZMA | Required-entry VFS ownership; changelog boundary for payload encryption |
| 9.0 | New compression system and LZMA-ultra documented | Interpret handler evidence structurally; version numbers alone are insufficient |
| 9.5.5 builder | BitRock-branded CookFS2/LZMA | Same physical route with verified LZMA extraction |
| 16.1.0 builder | CookFS2/LZMA and additional action vocabulary | Research coverage without a new container handler |
| 19.5 | Native Windows x64 runtime introduced | Native PE machine can establish 64-bit runtime and registry view |
| 20.2 | VMware branding removed in favor of InstallBuilder | Branding boundary only |
| 23.1.0 builder | Backstaff branding; x86 launcher; CookFS2/LZMA | Same route, later producer identity |
| 26.8.0 x64 builder | Native x64 launcher; CookFS2/LZMA; current project vocabulary | Current route, 64-bit registry view, source-backed metadata and page checks |

#### Legacy Metakit generation

InstallBuilder 3.6.0 and 3.7.0 builder installers contain 317 VFS records and project 88 installed payload files below the `origindist` directory. A nominal archived 4.2.0 URL yielded media whose recovered project identifies itself as 4.5.3. That artifact contains 380 VFS records and 107 projected payload files. Record the recovered identity. An archive filename is not trustworthy evidence.

The route stores `project.xml`, `origindist`, `manifest.txt`, Tcl/Tk support files, and application files in one Metakit VFS. Application `contents:B` rows are either stored bytes or RFC 1950 zlib streams. The absence of CookFS is expected and is not a payload error.

Old launchers are commonly UPX-packed and can contain thousands of incidental zlib-looking byte pairs. Candidate scanning is a metadata fallback only. Complete payload parsing starts from the validated Metakit root and schema.

#### CookFS2 generation

CookFS2 moves application file data into compressed pages while retaining the compiled project in Metakit. The file index maps logical paths to page numbers, page offsets, sizes, and modification times. Physical component/folder names still require project mapping before they become installed paths.

The same `CFS0002` route spans several product eras and compression choices. Stored, Deflate, BZip2, and the observed unencrypted LZMA handler have distinct page framing but share the footer and index model. A new compression algorithm is not automatically a new container generation.

InstallBuilder 8.2 introduced encrypted payload support. A version at or above this boundary does not prove encryption. Detection requires encrypted/custom handler or project markers. The parser reports encrypted media and requires the project password and never tries default or harvested passwords.

#### Runtime-template evidence

Static extraction of recovered 3.7.0, 4.5.3, 7.2.5, 8.2.0, 9.5.5, 16.1.0, 23.1.0, and 26.8.0 builders produced 15 distinct Windows runtime templates. Builders package these under paths such as `paks/windows*.pak`. Differences include packing, PE bitness, branding, and supported project vocabulary. Generated installers still reduce to the two physical routes documented here.

The builder itself remains a TclKit/Metakit application. Some shipped Tcl files use TclPro bytecode. These files are research evidence about runtime ordering and defaults. They are not parser dependencies and are never evaluated during package analysis.

#### Branding history

| Era | Common branding | Parsing rule |
| --- | --- | --- |
| Early releases | BitRock InstallBuilder | Accept only with structural project/container evidence |
| VMware era | VMware InstallBuilder | Treat as the same family; do not create a VMware-specific route |
| 20.2 transition | InstallBuilder | Branding changed without proving a physical format change |
| 23.1 and later observed media | Backstaff InstallBuilder | Keep producer branding separate from package publisher metadata |

The package `vendor` field is the installed application's publisher. It must not be replaced with BitRock, VMware, or Backstaff unless the builder itself is the package being installed.

#### Unavailable and misleading historical media

The archived 2.6.1 URL resolves to 3.7.0 media. Available 5.4.15 captures are HTML, replay failures, or redirects to later releases. None is a valid distinct installer. These observations do not prove that 2.x or 5.x used unsupported structures. They only mean those versions are not fixture evidence.

Do not add a format-catalog row from a URL label, changelog entry, or MIME type. A historical artifact becomes useful when it has a valid PE, a recoverable project, and a bounded structure that differs from existing routes or confirms a currently unsupported path.

#### Extension rule

Add a structural route only when a fixture requires different ownership, framing, offset, compression, integrity, or extraction logic. Add a capability boundary when the physical route remains the same but source or controlled output proves a semantic change. Keep uncertain release mappings as candidates without forcing one exact builder version.

### Mental model

An InstallBuilder Windows installer is a native TclKit-derived PE launcher with an embedded Metakit virtual filesystem. The Metakit database owns the compiled `project.xml` and runtime support records. Older installers also keep application payload bytes in Metakit. Later installers use a separate CookFS2 store made of independently compressed pages, a file index, page integrity records, metadata, and a terminal `CFS0002` footer.

```text
distributed installer
+-- native Windows PE launcher
|   +-- requested-execution-level manifest
|   +-- Tcl/Tk and installer runtime
|   `-- optional UPX packing or Authenticode data
+-- one or more Metakit VFS databases
|   +-- project.xml
|   +-- origindist and manifest.txt control records
|   `-- runtime files or legacy package payloads
`-- optional CookFS2 package store
    +-- compressed pages
    +-- page integrity records and size table
    +-- compressed file index and metadata
    `-- CFS0002 footer

compiled project
+-- package identity and installation parameters
+-- components, folders, files, and platform selection
+-- built-in uninstaller and Windows ARP policy
+-- action lists, conditions, registry operations, and associations
+-- shortcuts, services, tasks, environment, ACL, and execution actions
`-- UI policy, command-line modes, requirements, and custom logic
```

The parser keeps three layers separate. Container structures prove which bytes belong to the installer and permit bounded extraction. `project.xml` describes intended behavior. The runtime supplies target-machine state, user choices, command-line values, downloaded resources, Tcl results, and external-process effects. Static analysis may resolve the first two layers but must not invent the third.

## Metadata projection

### Physical identity and logical identity

Metakit and CookFS use several independent namespaces. A physical VFS record can be a builder runtime file and may never be installed as payload. A CookFS path may encode component and folder identifiers that differ from the final installation path. The project maps those records to destinations.

| Layer | Identity example | Use |
| --- | --- | --- |
| Metakit database | `HeaderOffset`, `Distance`, root descriptor | Owns one virtual filesystem |
| Metakit VFS path | `project.xml`, `origindist`, `dist/...` | Selects project and legacy payload records |
| CookFS physical path | component/folder-relative storage path | Locates page-backed bytes |
| Project folder | component name, folder name, destination | Maps physical records to installed paths |
| Installed path | `%ProgramFiles%\Vendor\Product\app.exe` | Architecture, dependency, shortcut, and manifest evidence |

Required-entry ownership prevents a second embedded TclKit or runtime database from being mistaken for the package project.

### Scope, elevation, registry view, and architecture

These concepts are independent:

| Concept | Main evidence |
| --- | --- |
| Package scope | built-in HKLM ARP route, explicit HKLM/HKCU actions, `requireInstallationByRootUser`, and requested execution level |
| Shortcut scope | `installationScope` |
| Registry view | native launcher bitness or `windows64bitMode` |
| Installed architecture | extracted source-referenced application executables and adjacent dependencies |
| Elevation behavior | PE manifest and `requireInstallationByRootUser` |

An x86 launcher can install x64 files and write the 64-bit registry view when `windows64bitMode` is enabled. Native x64 Windows runtimes appeared in InstallBuilder 19.5, but this historical boundary does not prove the architecture of every later package.

## Limits and gaps

### Execution boundaries

InstallBuilder can run programs during initialization, installation, presentation, rollback, and uninstallation. Only successful installation phases can own persistent installed-state evidence. A final-page `runProgram` normally launches the application after setup and cannot by itself replace the outer installer ProductCode. A persistent installation-time child installer may own ARP, dependencies, switches, or additional files and must be analyzed separately.

```text
outer InstallBuilder process
+-- evaluates project parameters and rules
+-- extracts selected payload files
+-- creates uninstaller and optional built-in ARP row
+-- applies persistent actions
+-- may execute nested installer or prerequisite
`-- may launch application on the final page

physical containment does not imply ARP ownership
```

`NestedInstallerCandidates` contains embedded installer-like programs called from installation phases. `ExecutedPayloads` retains all payload-owned executions. Presentation launches remain separate evidence.

### Trust boundaries

All offsets, counts, paths, sizes, compression records, hashes, XML nodes, actions, and expressions are untrusted installer input. Validate them before allocating memory or writing files. Keep the following data outside automatic evaluation:

- Tcl source, TclPro bytecode, and custom expressions.
- External program, DLL, script, and downloaded-resource behavior.
- Passwords and password-derived payload keys.
- Target-machine registry, filesystem, service, and Windows-version state.
- Project variables whose final value depends on command-line input or UI.

The parser may return exact source and known variable values for an agent to inspect. It must not evaluate that source on the host.
