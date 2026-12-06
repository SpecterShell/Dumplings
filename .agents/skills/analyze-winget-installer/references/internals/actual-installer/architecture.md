# Actual Installer architecture

See the [family overview](overview.md) for supported formats and source references.

## Parsing behavior

### Builder, runtime, and media

Actual Installer Builder authors project state and compiles it into a native setup runtime plus data containers. Distributed setup media does not expose the builder project as a typed object model. The stable static boundary is the embedded INI and the archive catalog around it.

```text
builder project
  |
  +-- compile identity, policy, and operations
  +-- assign numeric logical file indexes
  +-- compress application payloads
  +-- include language and helper resources
  `-- link native setup runtime
       |
       `-- distributed PE with appended containers
```

The setup runtime reads `setup.ini` or `aisetup.ini`, resolves variables, checks requirements, chooses scope and destination, materializes payload files, applies system effects, invokes configured commands, and creates uninstall state. Some values are fixed at build time; others come from launch context, user choices, the registry, INI files, text files, network requests, or external commands.

### Configuration domains

The compiled configuration contains several independent evidence domains.

| Domain | Representative fields | Static confidence |
| --- | --- | --- |
| Package identity | `AppName`, `AppVersion`, `CompanyName`, GUID | High when literal |
| Builder identity | `AIVer` or equivalent version field | Compatibility evidence only |
| Scope and elevation | `InstallLevel`, administrator flags, PE manifest | High for fixed policies; conditional for dual scope |
| Paths | installation directory, alternate directory, main executable, uninstaller | High after deterministic variable resolution |
| Payload catalog | numeric file rows and archive entries | High for directly mapped entries |
| Built-in uninstall | enablement, visibility, GUID, display metadata | High for supported GUID generations |
| Custom system effects | registry, extensions, shortcuts, commands | High only for literal decoded records |
| Runtime requirements | operating system, architecture, prerequisites, network, running applications, and installed-version bounds | Decoded where represented by supported setup keys |
| Dynamic values | registry/INI/network lookups, `<V>`, custom variables | Unresolved without runtime evidence |

### Format history

#### Route selection principle

Actual Installer routes are selected from the validated physical container sequence. The builder version then checks whether that sequence is expected for the claimed generation. A conflicting version produces a diagnostic but cannot redirect parsing into a structurally incompatible decoder.

#### Verified chronology

| Route | Verified version or artifact | Change established by the fixture |
| --- | --- | --- |
| `Cabinet3` | 3.8 builder installer | `setup.ini` in the first CAB; one later CAB per ordered file row |
| `Cabinet4` | 4.8 builder installer | metadata name changes to `aisetup.ini`; metadata remains first; ARP uses an AppName key and versioned display name |
| `Cabinet5` | 5.2 builder installer | metadata CAB moves to the end; Product GUID based ARP confirmed in VM |
| `Zip6Plus` | 6.6 and 6.7 builder installers | payload storage changes from one-file CABs to decimal-indexed ZIP entries |
| `Zip6Plus` | 8.0, 8.2, 8.3, and 8.4 builder installers | same physical route with later metadata fields and x64/scope behavior |
| `Zip6Plus` | fixed 9.6 builder installer | later fixed-version media remains on the numbered-ZIP route with 43 mapped payloads |
| `Zip6Plus` | Actual Updater 4.8.1 built by 9.2 | separate updater product remains structurally compatible and uses guarded encoded command fields |
| `Zip6Plus` | 9.8 compiled configuration in current 10.0 online wrapper | dynamic version and online behavior remain on the numbered-ZIP route |
| `Zip6Plus` | Actual Updater Free 5.0 | product subtype uses the same structural parser without product hardcoding |
| `ZipExternalData` | documented Setup EXE + Data structure plus synthetic 7z fixture | metadata-only executable route and bounded caller-supplied companion extraction; real 9.6 output is a Zip6Plus hybrid with embedded generated files |

The current format catalog deliberately uses broad major-version compatibility bounds after structural selection. It does not claim that every release within a range has been validated.

#### Cabinet3

The 3.8 fixture starts the verified line. The first CAB contains `setup.ini`; following CABs normally contain one payload each. The `[Files]` table uses numeric keys and bare `?` field separators. The visible Apps & Features policy can be recovered, but the supported configuration does not expose a Product GUID, so the uninstall-key identity remains unresolved.

```text
PE -> metadata CAB -> payload CAB 0 -> payload CAB 1 -> ...
```

#### Cabinet4

The 4.8 fixture retains metadata-first ordering but renames the configuration to `aisetup.ini`. The payload mapping remains positional. A checkpointed `/S` installation completed with exit code 0 and proved that this pre-GUID runtime uses literal `AppName` as the uninstall-key identity and writes `AppName AppVersion` as the visible display name.

```text
PE -> metadata CAB containing aisetup.ini -> payload CABs
```

#### Cabinet5

The 5.2 fixture places payload CABs before the metadata CAB. The real builder setup has 52 logical `[Files]` rows and 51 direct payload CABs. Its unmatched row repeats `<InstallDir>\Uninstall.exe`, which is already supplied by an earlier physical payload record. The parser classifies it as `DuplicateLogicalRecord` and does not shift subsequent cabinets. The metadata `AIUninstall.exe` is byte-identical to the mapped uninstaller in this fixture, but that observation does not prove the later runtime-patching route.

```text
PE -> payload CAB 0 -> ... -> payload CAB 50 -> metadata CAB
```

A checkpointed silent installation of the 5.2 builder confirmed its GUID uninstall key, machine scope, 32-bit registry view, display fields, install location, icon, and uninstall command. This fixture anchors the modern ARP model but does not prove every 5.x project option.

#### Zip6Plus

Version 6.x replaces the one-CAB-per-file sequence with one or more standard ZIP ranges. Payload entries use decimal names such as `0`, `1`, and `42`. The metadata ZIP contains `aisetup.ini` and non-payload resources. Central-directory offsets are relative to each embedded ZIP start, so each archive must be independently rebased and bounded.

```text
PE
+-- payload ZIP 0
|   +-- entry 0
|   +-- entry 1
|   `-- central directory and EOCD
+-- optional additional payload ZIPs
`-- metadata ZIP
    +-- aisetup.ini
    +-- language and helper entries
    `-- central directory and EOCD
```

Later builder releases preserve the route while expanding the configuration model. Scope selection, x64 compliance, online variables, and updater products belong to metadata and runtime interpretation; they do not require a new archive decoder.

#### ZipExternalData

Setup EXE + Data is a packaging mode alongside `Zip6Plus` (separate from it). Its executable can retain only the metadata ZIP while `DataFileName` identifies a separately distributed 7z/LZMA archive, but controlled 9.6 builder output retains a numbered payload ZIP for generated uninstaller files and stores application files in the companion archive. The parser therefore keeps physical format generation separate from compiled media mode and expands only a caller-supplied local archive.

The separately distributed `Downloader.exe` has no validated Actual Installer setup container sequence. A shared publisher and product naming are insufficient detection evidence, and the parser rejects it.

#### Observed delimiter history

Real `[Files]` rows from 3.8, 4.8, 5.2, 6.6, 8.0, and 9.x configurations use bare `?` separators. This is not limited to the first two cabinet generations. Registry and extension rows use the `*?` separator in observed later media. The parser accepts both forms where the table route permits them, but field meanings remain table- and generation-specific.

#### Unsupported chronology

Actual Installer 1.x, 2.x, and releases before the verified 3.8 artifact have no durable structural fixtures in the current corpus. There is no compatibility claim for those releases. The reader rejects layouts it cannot match without imposing a release cutoff on layouts it can match. A different metadata position, container framing, or payload identity requires its own structural evidence.

### Mental model

An Actual Installer setup is a native PE bootstrapper followed by independently bounded Microsoft Cabinet or ZIP archives. One archive contains `setup.ini` or `aisetup.ini`, language resources, and helper templates. Other archives carry application files. Setup EXE + Data media instead keeps its source-directory tree in a companion 7z/LZMA archive. The INI is the logical catalog: numeric `[Files]` keys identify embedded payload entries and their values describe intended destinations. Physical archive order and logical file identity are separate concerns.

```text
distributed setup
+-- native PE runtime
+-- optional alignment or runtime-owned overlay bytes
+-- one or more payload containers
+-- one metadata container
|   +-- setup.ini or aisetup.ini
|   +-- language and UI resources
|   `-- uninstaller/updater helper material
`-- optional signed or trailing envelope

compiled configuration
+-- package identity and version expressions
+-- scope, elevation, architecture, and destination policy
+-- logical file table
+-- built-in uninstall and Apps & Features policy
+-- registry and association records
+-- shortcuts and commands
`-- requirements, custom variables, media sources, and runtime options
```

The parser must keep three layers distinct. Container records establish physical bytes. Compiled INI records describe intended operations. Runtime state supplies dynamic variables, downloaded data, selected scope, elevation identity, conditions, generated files, and child-process effects. Static analysis must not manufacture the third layer from the analysis host.

## Metadata projection

### Physical and logical identity

A physical container is identified by an absolute offset and validated length. A physical entry is identified inside that container by its archive name. A logical installed file is identified by a numeric `[Files]` key and a destination expression. These identities happen to align differently by route.

```text
Cabinet3/4/5
[Files] row order N -> Nth payload CAB -> first CFFILE entry

Zip6Plus
[Files] numeric key N -> ZIP entry whose leaf name is decimal N
```

The parser never treats a filename in a metadata archive as an installed payload merely because it resembles a product file. Language resources and helper executables belong to the metadata container until a structured record maps them into installed state or a route capability is backed by installed-file equality evidence. The latter currently applies only to Cabinet5 and numbered-ZIP generated uninstallers.

### Identity domains

Do not conflate the setup runtime version, builder version, application version, Product GUID, and uninstall key.

- The PE file version can describe the setup engine or builder package.
- `AIVer` identifies the builder/compiler generation when present.
- `AppVersion` describes the installed application only when it is literal.
- The Product GUID identifies modern built-in Apps & Features registration and update relationships.
- Legacy media can register an uninstall entry without exposing a GUID in the parsed configuration.
- An explicit custom `[Registry]` record can create another uninstall key unrelated to the built-in Product GUID.

An online setup can therefore have a valid builder version and Product GUID while leaving the final application version unresolved.

### Scope, registry identity, and elevation

Scope policy, registry hive, registry view, and process elevation are separate axes. `InstallLevel` can permit one scope or a user-selectable pair. The selected scope chooses the ordinary built-in uninstall hive. The x64-compliance setting chooses Program Files and registry view. The PE execution level describes launch behavior and does not always match the final target scope in a split-elevation route.

Actual Installer documentation describes additional registry redirection behavior. In particular, an unelevated write targeting HKLM can be redirected by installer policy, and an elevated process can run under the elevated account and differ from the original interactive user. The runtime provides options for scope-aware or original-user behavior in current generations. The current parser preserves literal roots and resolves `HKDE` from the compiled default scope, but it does not simulate every split-token registry rule. VM evidence remains required where authored records and launch identity interact.

## Limits and gaps

### Execution boundaries

Static parsing stops at external behavior. The following records show that further work is required, without proving the child effect:

- A command that starts another installer or application.
- A variable populated from the registry, a file, an INI value, a URL, or a downloaded file.
- A helper whose installed bytes differ from the source helper or have not been compared for the selected route.
- An external setup-data archive not embedded in the PE.
- A custom registry expression containing unresolved variables.

No parser operation executes the setup, an extracted payload, a generated uninstaller, or a configured command.

### Trust boundaries

All offsets and sizes originate in an untrusted executable. CAB headers, ZIP central directories, INI lengths, table counts, destination paths, and expanded sizes require independent bounds. Authenticode establishes signer integrity for signed bytes but does not make archive paths safe. A structurally valid archive does not prove that its entries represent installed files. A valid configuration does not prove that all conditional operations run.
