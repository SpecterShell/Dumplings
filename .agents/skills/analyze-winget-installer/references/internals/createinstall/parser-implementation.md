# CreateInstall parser implementation

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Archive discovery and extraction

`Get-CreateInstallArchiveLayout` inspects up to 16 `GEA\0` candidates starting at the PE overlay, or at offset zero for a standalone GEA image such as the `SETUP_TEMP` resource. It returns the first layout whose header, catalog, volume identities, and logical size map validate. Missing companions can leave the catalog readable with `AllVolumesAvailable=false`. A mismatched or truncated companion on an otherwise established layout is an integrity error.

`Expand-CreateInstallInstaller` resolves source and destination paths, extracts every catalog entry when `-Name` is omitted, and applies shared safe-path and collision handling. Interactive calls default to prompting only on an actual collision; internal analysis passes `Rename`. Store and LZGE blocks use bounded managed readers. Gentee PPMd-I uses the source-shipped managed provider because the standard SharpCompress PPMd model is wire-incompatible.

The exporter returns `FileInfo` objects for files written and verifies each against its declared expanded size and Gentee CRC. The default `MaximumExpandedBytes` is 16 GiB across files written, checked before opening each selected output. Replay of unselected solid blocks is subject to the per-block limits and is not charged as expanded output. On decode, size, or CRC failure the exporter attempts to remove the failing file. Earlier successful outputs are not rolled back.

## Parsing behavior

### Structural detection

`Test-CreateInstall` resolves the source path, validates the PE, decodes the one `.gentee` program, verifies its GE header CRC and object table, and requires a referenced `MAINVAR` table with the source-consumed project keys. It intentionally does not require a GEA archive because valid setup and uninstaller programs can contain no packaged files.

`Get-InstallerStructuralExeFamilyCandidate` uses this bounded test as high-confidence evidence. This route prevents no-payload CreateInstall programs from falling through to portable PE analysis and avoids depending on `CreateInstall`, `Novostrim`, or `.ciq` strings. Text markers remain low-confidence routing hints and are rejected when the structural parser does not validate.

### Route selection

`CreateInstallFormatCatalog.psd1` contains independent descriptors for GE programs, GEA widths, Add/Remove profiles, install-group profiles, and operation profiles. Handlers select a route from structural facts such as argument count, required and forbidden literals, native imports, direct call targets, and validated list field counts.

Object IDs and linked function names are not stable after Gentee linking and dead-code elimination. A new handler must not route by an observed object number or a package-specific function name. Use an exact source-backed fingerprint and reject multiple matches.

### Extending the parser

Add a catalog route only after a source or controlled fixture establishes the record grammar. Add valid, truncated, oversized, and competing-fingerprint tests. For operation routes, verify source field count, runtime parameter count, literals or native imports, condition position, and output semantics. For archive changes, verify full extraction CRCs on a distinct real fixture.

Changes affecting ProductCode, scope, silent behavior, uninstaller commands, or child installability need VM installed-state evidence. Changes that only expose bounded raw evidence do not become manifest fields until their runtime meaning is proven.

### Operation routes

The current structural catalog contains these generated operations:

| Route | Physical discriminator | Decoded behavior |
| --- | --- | --- |
| `Direct5` | five-parameter `unpackgroup` target | group, destination, overwrite mode, condition, wildcard |
| `Extended6` | six-parameter `unpackgroupex` target | Direct5 plus a per-file option-list offset |
| `RegistryList5` | five-parameter `regsetsex` wrapper and five-field rows | hive, subkey, name/type/value/condition rows, registry view, outer condition |
| `ExtensionList2` | extension command and two-field variable rows | extension and ProgID association registry writes |
| `ShortcutDirect10` | generator literals preceding `shortcutex` | shortcut, target, arguments, comment, icon, work directory, show mode, condition |
| `ShortcutList10` | one-parameter `shlist` target and ten-field rows | shortcut and target path/name pairs, arguments, icon, work path/name, condition, ignored configured comment |
| `RunDirect8` | six-parameter `run` target fed from eight project fields | executable, arguments, working directory, wait, condition |
| `RunMsi11` | six-parameter `runmsiex` target and source-defined MSI template | action, quiet/passive, no-restart, log, wait, interface, nested MSI path, condition |
| `EnvironmentSetList5` | one-parameter `globsets` target with the literal `Environment` registry route and five-field rows | variable name, value, machine/user bit mask, condition, comment |
| `EnvironmentAppend4` | four-parameter `globappend` target with exact literals `g_append`, `g_append`, `;`, `Environment` | variable name, path/value, machine/user bit mask, condition; operation is `Append` |
| `EnvironmentDelete4` | four-parameter `globdel` target with exact literals `g_append`, `Environment`, empty string, `g_append`, `g_append`, `;`, `Environment` | variable name, path/value, machine/user bit mask, condition; operation is `Remove` |
| `VisualCppCheck6` | six-parameter routine containing the source-defined MSI product and `RuntimeMinimum` probes | architecture, eight Visual C++ generation flags, AND/OR mode, result macro, failure message, condition |
| `ServiceCreate8` | seven-parameter wrapper that calls the six-parameter service core containing `System\CurrentControlSet\Services` | binary path/name pair, service name, display name, description, start type, run-after-create flag, condition |
| `ServiceStart1`, `ServiceStop1`, `ServiceDelete1` | one-parameter helpers calling exact `StartServiceW`, `ControlService`, or `DeleteService` imports from zero-parameter generated event functions | service name, operation, and guarding condition |
| `RegistrationList6` | one-parameter list handlers identified by the source literals for Fonts, `regsvr32`, or `RegAsm` | font registration, COM/ActiveX/type-library registration, or .NET assembly registration with conditions |
| `ScheduledTaskCreate13`, `ScheduledTaskDelete2` | eleven- or two-parameter routines importing `newtask` or `deltask` from `citools.dll` | task identity, executable, arguments, working directory, trigger, schedule fields, condition, or deletion |
| `CopyDirect7`, `CopyList7` | five-parameter `cicopy` literal fingerprint or one-parameter seven-field list route | source and destination paths, search or overwrite behavior, and condition |
| `DownloadList8` | three-parameter `downloadfilesex` fingerprint and an eight-field list | resolved URL, destination, overwrite behavior, result macro, TLS-support flag, and condition |
| `Decompress7z8`, `DecompressCab7`, `DecompressZip6` | source-specific routine literals and parameter counts | nested archive path, destination, overwrite or option flags, include/exclude wildcards, and condition |
| `IniSet6`, `IniDelete6` | five-parameter routine distinguished by `GetPrivateProfileStringW` and `WritePrivateProfileStringW` imports | INI path, section, key/value or deletion, encoding/BOM flags, and condition |

Operations whose condition is false are omitted. Unknown conditions are retained as conditional evidence. Deterministic custom registry writes run after the generated setup body and therefore replace built-in values with the same hive, view, key, and name when reconstructing final ARP state. Visual C++ package identifiers are advisory mappings from the checked generation and architecture. The parser does not mutate manifest dependencies because the check does not encode a complete package-version constraint.

Command availability is capability-based (independent of setup version). Across the cached official builder media, copy, download, cabinet, INI set/format, service, directory, delete, rename, attribute, and replace modules are present from 5.9.0; scheduled-task, 7z, and ZIP modules appear from 5.19.1; INI line insertion appears from 6.0.0; text insertion and deletion appear from 6.2.1; and INI-key deletion appears from 6.4.0. These ranges document observed source availability only. The parser still requires the compiled routine structure before reporting an operation.

### Detection invariants

Full installer detection requires all of the following:

- A valid PE with exactly one `.gentee` section.
- One bounded `Gentee Launcher\0` header whose self-offset and section ranges agree.
- A valid GE major version 4 program with object records ending at `ProgramSize`.
- A structurally valid `MAINVAR` table at a bytecode-referenced candidate offset. Identical name/value maps may occur in more than one candidate. Conflicting valid maps are rejected.

A GEA archive is optional for installer identity but mandatory for extraction. Standalone GEA data can be inspected through archive internals and synthetic tests, but it is not accepted as a CreateInstall setup executable.

## Metadata projection

### Condition handling

`Resolve-CreateInstallCondition` evaluates the source-defined literal and project-macro subset. Unknown `@function` routes remain unknown. `Get-CreateInstallGenteeExpressionEvidence` provides bounded commands, literals, callees, variable candidates, context, and affected fields for review.

An operation with a false condition is excluded. An operation with an unknown condition remains typed conditional evidence and contributes a structured diagnostic. Do not merge a conditional registry value into deterministic ARP state or select a conditional payload as the only architecture witness.

### Installed-file and payload analysis

The physical GEA catalog is not the installed file list. The parser applies compiled group IDs, wildcards, destinations, conditions, and per-file options to derive `InstalledFiles`. Selected application paths are materialized into a temporary directory only when PE architecture or dependency analysis requires file paths. Archive-relative paths are matched exactly after safe normalization, so duplicate basenames in different folders cannot select the wrong payload.

Selected extraction reuses one main-volume stream. It walks backward from the first selected entry to an entry marked non-solid or whose first block resets history (Store or order greater than one), then decodes through the last selected entry. This preserves solid continuation without requiring every earlier file to be decoded. Historical CreateInstall 5.9 GEA1 and modern 8.x GEA2 builders exercise both width profiles.

### Representative evidence

Regression coverage includes selected official builder installers between 5.9.0 and 8.11.2, Balabolka's selected PPMd payloads, custom ARP writes, and x86 Visual C++ 2019 prerequisite check, a generated `runmsiex` route, a generated no-payload project, synthetic stripped-symbol system-operation calls and list records, a stored block split across a main file and companion volume, mismatched companion identity, malformed synthetic GEA records, and rejected pre-CreateInstall Gentee Installer artifacts. Proprietary binaries remain in the external fixture cache.

## Limits and gaps

### Diagnostics

Raw parser diagnostics are context-neutral. They identify source, kind, affected areas, affected manifest fields, and bounded evidence. Detection, full analysis, manifest authoring, manifest update, and extraction assign severity through the shared scenario policy.

Expected incomplete conditions include missing companion volumes, unresolved macros, dynamic predicates, external downloads, opaque DLL effects, encrypted entries, unrecognized environment mutation routines, and nested archives not recursively projected. Current `globappend` and `globdel` routines are separated by their exact source-backed GE4 literal sequences; an altered sequence remains `AppendOrRemove` without guessing. Invalid offsets, CRC failures, impossible counts, malformed records, unsafe paths, and inconsistent volumes are format errors (never ordinary warnings).

`UnresolvedFields` is reserved for fields whose value cannot be returned safely. Diagnostics can be broader than that collection because a package may have an authoritative ProductCode while a separate conditional registry operation remains relevant to protocols or other metadata.

### Remaining unsupported behavior

Arbitrary Gentee `@function` expressions are exposed with their bounded function and variable evidence but are not executed. The current `globappend` and `globdel` routes are distinguished by exact source-backed literal sequences verified in controlled 8.11.2 media; an unknown sequence remains `AppendOrRemove`. INI formatting, insert/delete text transforms, generated-file operations outside the implemented copy routes, indirect calls whose operands cannot be reduced to source-backed literal/list forms, runtime DLL side effects, and password-protected payloads remain unresolved. Nested 7z, cabinet, and ZIP operations are reported, but their inner catalogs are not recursively projected into the installed-file list.

The pre-CreateInstall Gentee Installer product is a separate future parser family (it is not an uncovered CreateInstall release).

## Performance considerations

### One-pass ownership

`Get-CreateInstallInfo` decodes the GE program once and reuses its object table, command cache, function index, external-import index, project variables, and list buffer for every operation analyzer. The GEA layout is parsed once. Block headers are enumerated without expanding payloads, and selected files are materialized only when architecture or dependency analysis needs filesystem paths.

Helpers accept the parsed `Program`, `ProjectVariableEvidence`, or `Layout` object when one already exists. A new route must follow the same ownership model. An inner function must not call `Get-CreateInstallInfo` or reopen the complete installer.

### Performance and memory

The stored and expanded GE program ranges are capped at 64 MiB. GEA header, catalog metadata, and individual compressed or expanded blocks have 256 MiB bounds. The GEA catalog is capped at 1,000,000 entries and 1,024 volumes, and selective payload analysis at 256 MiB of output. A logical read visits only the physical slices it needs. Spanned media is never joined into a single file or buffer.

Typed lists and hash sets accumulate parser results without repeated PowerShell array growth. PE analysis uses the shortest selected application set and related native libraries. Temporary analysis files are removed in `finally` blocks.

`Source/Managed/CreateInstall/GenteeBytecodeReader.cs` owns bounded signature framing, opcode decoding, literal/import projection, typed opcode searches, unsigned literal collection, and row-list decoding. It skips serialized parameter and local-variable values when only command boundaries are needed. Routine matching also uses managed projections and helpers, while route policy and metadata composition remain in PowerShell. `Get-CreateInstallGenteeCommand -NoEnumerate` returns the cached typed command array as one borrowed, read-only object. Ordinary calls still enumerate commands.

LZGE continuation retains a typed byte array and uses `Buffer.BlockCopy` to copy only the retained tail of the prefix and decoded block. The [paired measurements](../../parser-development/performance-results.md#createinstall-typed-continuation-history) show a substantial allocation drop on the 8.11.2 builder for this change. Balabolka stayed near 613 MiB of cumulative allocation in that run. Those figures do not measure retained memory, and the pre-existing Balabolka full-extraction LZGE failure remained unchanged after 173 files. Selected extraction is covered separately.

The Boolean detector avoids GEA enumeration and payload decompression. Its extra structural call in generic EXE routing is acceptable because `.gentee` rejection occurs before GE decoding for unrelated PEs and prevents a much more expensive incorrect portable or wrapper path for valid no-payload media.

## Implementation mapping

- `Modules/Dumplings.Plugins/Plugins/Installer.CreateInstall/Plugin.psd1` registers the command module. `Installer.CreateInstall.psd1` names the native probe, inspect, and expand functions.
- `Modules/Dumplings.Plugins/Plugins/Installer.CreateInstall/Libraries/Installers/CreateInstallFormatCatalog.psd1` defines catalog version 5 and the independent structural profiles.
- `Modules/Dumplings.Plugins/Plugins/Installer.CreateInstall/Source/Managed/CreateInstall` owns the bytecode and LZGE readers. `Assets/Providers/SharpCompress.Gentee` owns the separate PPMd-I provider and source.
- `Modules/Dumplings.Plugins/Tests/Installers/CreateInstall.Tests.ps1` asserts route selection, bytecode and list framing, selected extraction hashes, and bounded failure behavior.

### Module boundaries

`CreateInstall.psm1` owns the public APIs, selected-payload analysis, and final result. `CreateInstallGentee.psm1` decodes GE programs and owns the validated format catalog and per-program function/import indexes. `CreateInstallOperations.psm1` interprets compiled operations and ARP evidence. `CreateInstallArchive.psm1` handles GEA layouts, companions, block decoding, and extraction. These modules exchange parsed program/layout objects and load locally beneath the public module.

## Representative fixtures

### Coverage

Coverage is structural. A supported capability has a bounded implementation and distinct evidence. It does not imply that every Gentee expression or external side effect is statically decidable.

#### Capability matrix

| Capability | GE4 + GEA1 | GE4 + GEA2 | GE4 without GEA |
| --- | --- | --- | --- |
| Structural installer detection | yes | yes | yes |
| Project identity and variables | yes | yes | yes |
| Stored GE program | supported route | supported route | supported route |
| LZGE-packed GE program | yes | yes | yes |
| Physical payload catalog | yes | yes | absent by design |
| Store extraction | yes | yes | not applicable |
| LZGE extraction | yes | yes | not applicable |
| Gentee PPMd-I extraction and solid continuation | yes where used | yes | not applicable |
| Spanned logical data | synthetic verified | route shared | not applicable |
| Installed-file projection | `Direct5` and `Extended6` | `Extended6` | empty unless files are external or generated |
| Built-in Add/Remove profiles | `Legacy3`, `Scoped4`, `Policy4`, `Extended5` | `Extended5` | supported when linked |
| Deterministic custom ARP writes | yes | yes | yes |
| Literal protocols and extensions | yes | yes | yes |
| Shortcuts, runs, registry, environment, prerequisites, services, registrations, tasks, copy, download, archive, and INI evidence | source-backed routes | source-backed routes | source-backed routes when linked |
| Payload architecture and PE dependencies | selective extraction | selective extraction | unavailable without local payload files |
| Encrypted payload extraction | no | no | not applicable |
| Arbitrary `@function` execution | no; bounded evidence | no; bounded evidence | no; bounded evidence |

#### Historical fixtures

| Fixture group | Route purpose |
| --- | --- |
| official 5.9.0 builder | oldest verified GE4/GEA1 media, `Direct5`, `Legacy3`, empty `silentpar` |
| official 5.19.1 through 6.3.3 builders | `Extended6`, `Legacy3`, GEA1, `-silent` corpus boundary |
| official 6.4.0 through 7.0.19 builders | `Scoped4` current-user argument and `InstallLocation` |
| official 7.0.26 through 7.1.3 builders | `Policy4` with `NoModify` and `NoRepair` |
| official 7.1.7 through 7.4.0 builders | `Extended5` estimated-size route on GEA1 |
| official 8.0.1 and 8.11.2 builders | GEA2 64-bit size fields and current operation set |
| `CrossPlusA.Balabolka` | production PPMd-I, solid state, conditional groups, Visual C++ check, extensions, and exact ARP identity |
| controlled Run MSI setup | source-backed `runmsiex` action, UI, restart, log, wait, and nested-path projection |
| controlled no-payload setup | valid GE4 installer with no GEA and no marker-dependent analyzer route |
| controlled Extended5 installed-state sample | exact HKLM 32-bit ARP value set, quoted uninstaller, install log, and generated no-GEA uninstaller |
| controlled environment-operation sample | exact GE4 `globappend` and `globdel` literal sequences and caller argument projection |
| synthetic spanned archive | companion name, identity, logical range translation, stored extraction, and missing-volume diagnostics |
| corrupted GE program and archive cases | header CRC, truncation, count, range, volume identity, checksum, and extraction-limit rejection |
| `ci2000.exe`, `setupgen.exe`, and `sgpro.exe` | negative predecessor-family controls |

The external fixture cache contains additional official point releases from 6.1.0, 6.1.1, 6.1.2, 6.2.1, 6.3.1, 7.0.14, 7.2.0, 7.2.1, 7.2.2, and 7.3.2. They are useful for transition research even when the table-driven committed regression set uses representative boundaries.

#### VM-backed evidence

The controlled Extended5 project was installed and uninstalled in the VM. Its visible ARP key, registry view, display values, install location, icon, uninstall command, policy values, and generated installation log matched static reconstruction. A trial setup invoked with `-s` remained interactive. The focused workflow still requires artifact-specific VM validation when a package's runtime conditions or external payloads affect submission fields.

#### Known gaps

| Gap | Current handling | Evidence needed |
| --- | --- | --- |
| pre-CreateInstall Gentee Installer products | rejected as a separate family | independent format and runtime model |
| builder releases before 5.9.0 or a structurally new release after 8.11.2 | reject unless an existing route validates completely | distinct media and source- or builder-backed route |
| arbitrary `@function` predicates | bounded command, literal, call, variable, and context evidence | source-grounded evaluator for a safe subset or VM result for the exact operation |
| unknown `globappend`/`globdel` variant | `AppendOrRemove` diagnostic | controlled compiler output establishing a new exact literal sequence |
| INI formatting and line insertion, text insert/delete, and remaining generated-file operations | retain source calls or unresolved behavior | route-specific source grammar and controlled output |
| indirect calls outside literal/list forms | preserve unresolved expression | bounded call-target proof |
| external linked DLL side effects | report import and execution evidence | static DLL analysis or VM comparison |
| password-protected GEA entries | catalog only, extraction disabled | independently licensed decryption implementation plus fixtures |
| recursively installed content from nested 7z, cabinet, or ZIP operations | report operation only | safe nested selection and ownership rules for each exact route |
| downloaded payload metadata | report URL and destination, never fetch | higher-level source workflow and target artifact analysis |
| generated-uninstaller quiet behavior | leave `QuietUninstallString` null | source-backed command-line route and cross-generation VM validation |
| family-wide process return codes | no override | controlled success, cancellation, prerequisite, and child-failure matrix |

#### Validation expectations

Detection changes need marker-only, ordinary `.gentee`-named, predecessor, no-payload, and supported real-media tests. GE changes need valid and corrupt header CRCs plus exact object-table termination. GEA changes need full-file CRC validation across Store, LZGE, PPMd, solid continuation, and spanned ranges. ARP, switch, scope, and child-installability changes require installed-state evidence when they affect a manifest.
