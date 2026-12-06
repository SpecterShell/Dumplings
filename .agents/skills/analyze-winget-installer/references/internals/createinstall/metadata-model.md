# CreateInstall metadata model

See the [family overview](overview.md) for supported formats and source references.

## Metadata projection

### Evidence hierarchy

The parser prefers compiled project values and deterministic operation calls over PE version resources. PE identity remains a fallback when a project value is empty or cannot be located. Registry values reconstructed from executable code take precedence for ARP-facing display metadata because they describe what Windows receives.

| Output | Primary evidence | Fallback or unresolved rule |
| --- | --- | --- |
| `DisplayName` | visible reconstructed ARP `DisplayName`, then `MAINVAR.progname` | PE `ProductName` only when project evidence is unavailable |
| `DisplayVersion` | visible ARP value, then `MAINVAR.ver` | PE `ProductVersion` |
| `Publisher` | visible ARP value, then `MAINVAR.compname` | PE `CompanyName` |
| `ProductCode` | exactly one deterministic visible uninstall-key leaf | null for zero, multiple, dynamic, or conditional identities |
| `Scope` | deterministic uninstall root | `requireAdministrator` can establish machine when no ARP route exists; otherwise null |
| `DefaultInstallLocation` | visible ARP `InstallLocation`, then `instlocal` when the `instlocation` route flag exists, otherwise `setuppath` | null when the selected macro remains dynamic or absent |
| switches and modes | resolved `MAINVAR.silentpar` | interactive-only when empty or unresolved |

### Macro resolution

Project expressions use `#name#` references. The parser recursively follows project variables under a depth bound and converts source-backed shell folders into manifest-safe paths. Examples include `%ProgramFiles(x86)%`, `%ProgramFiles%`, `%APPDATA%`, `%LOCALAPPDATA%`, `%COMMONAPPDATA%`, `%USERPROFILE%`, `%WINDIR%`, `%SystemRoot%\System32`, the Start Menu, desktop, fonts, and temporary directory.

Unknown macros are preserved in `UnresolvedFields` and diagnostic evidence. A runtime-populated value is not replaced with the corresponding folder on the analysis host. Relative path joining uses CreateInstall's authored path/name pairs and retains unresolved components without normalizing them away.

### Conditions

CreateInstall's source-backed `ifcondition` route supports an optional leading `!`, project or runtime macros, and zero-argument `@function` predicates. A macro is true when its string is nonempty and is neither `0` nor `false`, case-insensitively.

The parser resolves literal project macros. It exposes unresolved `@function` evidence through `GenteeExpressions`, including the guarded operation, object and call offsets, affected fields, operation context, referenced-function bounds, literals, direct callees, decoded commands, and transitive variable candidates. It does not execute arbitrary GE bytecode.

### Installed files

`ExtractedFiles` is the physical GEA catalog. `InstalledFiles` is the source-selected projection produced from `unpackgroup` or `unpackgroupex` calls, group IDs, wildcards, destinations, overwrite flags, and conditions. An archive entry omitted by every active group is not claimed as installed. A conditional group remains conditional evidence.

The extended route carries a per-file list with overwrite, attribute, wildcard, and condition fields. The parser validates the referenced table without associating a table by proximity. Installed paths are normalized only after macros and source paths are resolved.

### Registry and associations

Built-in Add/Remove calls generate deterministic registry writes. `regsetsex` tables add custom `REG_SZ`, `REG_DWORD`, `REG_EXPAND_SZ`, `REG_MULTI_SZ`, or binary-style values with explicit hive, subkey, registry view, and condition evidence. Later deterministic writes override earlier writes with the same hive, view, key, and value name.

The association projector consumes only literal deterministic `Software\Classes` records. Dedicated extension calls can establish an extension and ProgID when all parts resolve. Protocols and file extensions remain empty when their commands are conditional, macro-dependent, first-run-only, or represented only by text markers.

### System effects

The parser returns typed records for shortcuts, executed EXEs and MSI packages, environment changes, Visual C++ prerequisite checks, services, fonts, COM/type libraries, .NET assembly registration, scheduled tasks, file copies, downloads, nested archive extraction, and INI changes. It preserves operation-specific options and conditions but does not execute them.

The current four-parameter environment append and delete routines have distinct source-backed literal sequences and return `Append` or `Remove`. A structurally compatible routine with an unknown sequence remains `AppendOrRemove`. Prerequisite package identifiers are candidates derived from checked Visual C++ generations and architecture. They are evidence only (they do not imply automatic WinGet dependencies).

### Nested execution

`runmsiex` is decoded into MSI action, UI mode, restart policy, log path, wait behavior, source path, arguments, and condition. Ordinary run routes preserve executable, arguments, working directory, and wait behavior. A child path can be matched to `InstalledFiles` or `ExtractedFiles`, but the outer parser does not copy child ProductCode, architecture, switches, or return codes into the parent.

Downloads and nested 7z, cabinet, and ZIP operations identify content that may not exist in the outer GEA catalog. The parser reports URL, destination, filters, options, and condition where available. It never fetches a URL and does not recursively project an inner archive as installed files.

### Architecture and dependencies

The parser chooses source-selected application candidates, extracts only those files and relevant adjacent libraries into a temporary directory, and calls the shared PE architecture and dependency analyzers. `PayloadArchitectures`, `PayloadArchitectureInfo`, and `PayloadDependencyInfo` describe application payloads. `OuterArchitectureInfo` describes the setup runtime and must not be substituted for them.

Mixed or conditional payloads can produce more than one architecture. Dependency recommendations remain advisory because an imported DLL name does not prove that a separate package dependency is required or that the package's version range is correct.

### Setup runtime

#### Runtime phases

The native launcher maps the `.gentee` section, restores a packed GE program when required, initializes globals and linked imports, and enters generated project code. That code evaluates setup conditions, installs selected GEA groups, performs configured system operations, registers uninstall state, and may execute child payloads or launch the application. The generated uninstaller uses the same architecture to replay removal actions and the installation log.

The parser models compiled intent and does not run this sequence. Ordering matters for final state: custom registry calls after the generated setup body can replace built-in ARP values, and a later child executable can introduce effects that are absent from the outer program.

#### Silent installation

CreateInstall does not have a safe family-wide switch. The project variable `silentpar` defines the accepted argument. A resolved nonempty value produces `InstallerSwitches.Silent` and `InstallerSwitches.SilentWithProgress` with that exact spelling and produces all three modes: `interactive`, `silent`, and `silentWithProgress`. An empty or unresolved value produces only `interactive` and no switch fields.

The official 5.9.0 builder setup is interactive-only in parser evidence. Available official builders from 5.19.1 through 8.11.2 compile `-silent`. A controlled current setup invoked with `-s` still displayed the wizard, demonstrating why aliases must not be guessed.

The same switch is used for WinGet's silent and silent-with-progress fields because the runtime's authored silent route controls UI suppression without exposing two distinct progress modes. Confirm the actual UI and exit code in the VM for the package artifact before submission.

#### Elevation and scope

The built-in legacy Add/Remove routine writes through runtime registry context. Later `addremoveex` and `addremoveext` calls also carry a current-user Boolean. The parser combines that argument with the PE requested execution level and deterministic custom registry writes.

An explicit HKCU uninstall record proves user scope. An explicit HKLM record proves machine scope. `SHCTX` proves both possible roots but not which one a particular launch will choose, so `Scope` remains null and `SupportedScopes` contains both. A `requireAdministrator` PE manifest can establish machine scope when no deterministic ARP record exists. An `asInvoker` manifest alone does not prove user scope because the process may still write to a user-writable custom destination or launch an elevated child.

CreateInstall generally uses an x86 setup runtime. Registry view follows the executing runtime unless a custom registry operation selects another view. Program Files macros resolve according to the target route, so `%ProgramFiles(x86)%` is valid output for the common x86 runtime even on a 64-bit OS.

#### Child processes and prerequisites

Configured EXE and MSI runs can be synchronous or asynchronous and can be conditional. `runmsiex` can add quiet/passive, restart, and logging options to the nested MSI command. Those options describe the child invocation selected by the CreateInstall project. They do not prove that the outer setup itself has the same switch or return-code behavior.

Visual C++ prerequisite checks can inspect several generations and architectures, combine results, set a macro, show a failure message, and abort or route later operations. Bundled runtime installers may execute only when the condition is true. VM validation should test a clean machine when a prerequisite affects installability.

Downloads are runtime network operations. A package can contain no GEA payload and still install downloaded or generated content. Static analysis reports the source and destination but does not follow the URL because current server state is not part of the installer artifact.

#### Process results

No family-wide success-code override is authored by the parser. Record the exact process exit code during unattended VM validation. A successful install, a prerequisite refusal, a user cancellation, and a child-process failure can take different paths even when the outer runtime returns a conventional value.

#### Dynamic validation boundary

VM validation is required when an unresolved `@function`, user dialog, external DLL, registry or filesystem probe, download, nested installer, or previous-version state affects ProductCode, scope, architecture, silent completion, dependencies, or installed files. Capture before-install, after-install, and after-first-run installed state as appropriate. Compare the actual visible ARP key, view, values, install location, associations, services, tasks, and child effects with the parser output; a zero exit code alone is insufficient proof of success.

### Uninstaller and ARP

#### Built-in Add/Remove profiles

The Add/Remove implementation is a linked Gentee routine selected by structure (independent of PE version). Its source-defined value names and argument count provide a stable fingerprint.

| Profile | Observed builders | Call and emitted values |
| --- | --- | --- |
| `Legacy3` | 5.9.0 through 6.3.3 | `addremove`; key name, icon path, icon file; no `InstallLocation`, `NoModify`, `NoRepair`, or `EstimatedSize` |
| `Scoped4` | 6.4.0 through 7.0.19 | `addremoveex`; adds current-user selection and `InstallLocation` |
| `Policy4` | 7.0.26 through 7.1.3 | `addremoveex`; adds `NoModify` and `NoRepair` |
| `Extended5` | 7.1.7 through 8.11.2 | `addremoveext`; adds the estimated-size argument |

Dead-code elimination removes the whole family when Add/Remove Programs support is disabled. Absence of a built-in call is a valid program state (distinct from a parse failure). Custom registry operations may still create an uninstall key.

#### Registry reconstruction

The parser creates built-in writes using the exact routine arguments and resolved `MAINVAR` values, then appends deterministic custom `regsetsex` writes in execution order. Writes are grouped by root, registry view, and full uninstall key. Within a group, the final write for a value name wins.

```text
Software\Microsoft\Windows\CurrentVersion\Uninstall\<leaf>
+-- DisplayName
+-- DisplayVersion
+-- Publisher
+-- UninstallString
+-- DisplayIcon
+-- optional InstallLocation
+-- optional NoModify / NoRepair
`-- optional EstimatedSize
```

The key leaf becomes `ProductCode` only when exactly one deterministic visible entry remains. Multiple visible keys produce ambiguous evidence. Zero visible keys produce no ProductCode. A key is hidden when `SystemComponent` is nonzero, and a key without a nonempty `DisplayName` is not a visible Apps & Features record.

#### Scope and view

HKCU maps to user scope and HKLM maps to machine scope. `SHCTX` represents runtime-selected context and therefore contributes both supported scopes while withholding a single `Scope`. The registry view follows the x86 or x64 setup runtime for built-in operations; custom registry calls retain their explicit view selector.

ProductCode identity does not imply one scope. The same key leaf may be written under HKCU or HKLM depending on runtime context. A manifest that splits scope entries must validate both installed states; do not duplicate a single observed ARP row.

`addremoveex` and `addremoveext` choose the `InstallLocation` value exactly as the shipped source does. The existence of `instlocation` is a route flag; that branch writes macro `instlocal`. Otherwise the routine writes `setuppath`. Reading `instlocation` itself as the path changes runtime semantics and can produce an ARP value the installer never writes.

#### Uninstall command and icon

`MAINVAR.uninstexe` supplies the generated uninstaller path. The built-in route quotes a resolved path unless it is already quoted. The parser returns that exact quoted `UninstallString`. It does not fabricate a quiet uninstall command because the setup's `silentpar` does not by itself prove generated-uninstaller switch behavior.

The Add/Remove call can supply an icon path and filename. If it does not, the runtime uses the uninstaller path. Unknown language or runtime macros leave `DisplayIcon` unresolved so no host-expanded path is written.

#### Estimated size

`Extended5` accepts a compiled text argument. A value of `1` tells the runtime to derive kibibytes from the GEA archive summary. Another positive decimal value is written as a literal kibibyte count. Empty or zero writes no value. Balabolka compiles `56327`; a controlled sub-kibibyte project produced no `EstimatedSize` after integer rounding.

#### Installed-state witness

A controlled Extended5 install was compared value-for-value with the parser. The VM wrote one 32-bit-view HKLM key with quoted `UninstallString`, `DisplayName`, `DisplayIcon`, `DisplayVersion`, `InstallLocation`, `Publisher`, `NoModify`, and `NoRepair`. The generated `uninstall.ini` independently listed the same registry operations, and the generated uninstaller parsed as a no-GEA CreateInstall program.

This witness validates the route and value construction for that generation. Conditional custom writes, localized runtime strings, external DLLs, user-scope selection, and multiple uninstall keys still require artifact-specific installed-state comparison.

#### WinGet projection

Use `ProductCode` only when the parser proves one visible key. `AppsAndFeaturesEntries` may carry identity fields for review, but normal manifest optimization removes values redundant with installer-level ProductCode and default-locale identity. Hidden records remain in `ArpEntries` and must not be projected as visible matching rows.

### Condition expressions

The source-backed `ifcondition` routine accepts an empty string, an optional leading `!`, and one of two expression routes:

```text
empty       -> true
#name#      -> read `name` from defmacro; true when non-empty and not `0` or `false`
name        -> same macro lookup after trimming optional `#` delimiters
@function   -> resolve `function` with getid and invoke it with no arguments
!expression -> Boolean negation of either route
```

The parser resolves the macro route when `MAINVAR` or a known deterministic folder macro supplies the value. It does not execute `@function` bytecode. Every unresolved condition becomes one `GenteeExpressions` item with the guarded operation, call site, affected metadata fields, operation context, and variable evidence.

For an `@function`, the parser resolves an exact named function when its name survived linking. `ReferencedFunction` contains its GE object ID, parameter count, record bounds, literal strings, directly called GE functions, and at most 256 decoded commands. A longer function sets `CommandsTruncated` and avoids expanding an unbounded result. Identifier-like string literals are reported as candidate variables because generated predicates commonly pass names such as `oswindows`, `os64`, or `checkret` to macro-access helpers. The parser does not claim that every identifier literal is a variable.

`Variables` distinguishes compiled `ProjectVariable` values, deterministic `KnownMacro` values, and `RuntimeOrUnknown` names. It follows nested `#name#` references in project values so an agent receives the relevant value chain. A missing runtime value remains unknown. It must not be interpreted as an empty or false value.

This evidence is intended for bounded manual analysis. Simple source-grounded comparisons can be decided from the function commands, literals, callees, and known values. Conditions that depend on OS probes, previous operations, user choices, external DLLs, registry or filesystem state, or unsupported opcodes still require both-branch preservation or controlled VM validation.

### Add/Remove Program routes

The Add/Remove routine is classified independently from archive version:

| Route | Observed builders | Structural behavior |
| --- | --- | --- |
| `Legacy3` | 5.9.0 through 6.3.3 | `addremove` takes key/display name, icon path, and icon file; it lacks `InstallLocation`, policy, and size writes. |
| `Scoped4` | 6.4.0 through 7.0.19 | `addremoveex` adds the current-user Boolean and `InstallLocation`. |
| `Policy4` | 7.0.26 through 7.1.3 | `addremoveex` also writes `NoModify` and `NoRepair`. |
| `Extended5` | 7.1.7 through 8.11.2 | `addremoveext` adds the estimated-size argument and all later values. |

Dead-code elimination removes the entire built-in routine when a project disables Add/Remove Programs. That is a valid no-built-in-ARP state. The parser combines built-in and deterministic custom uninstall-key writes in execution order, excludes `SystemComponent=1` or nameless records from visible Apps & Features evidence, and emits one ProductCode only when exactly one visible key remains.

A live install/uninstall cycle of a generated Extended5 project confirmed the parser value-for-value: one 32-bit-view `HKLM` key named after the program, exactly `UninstallString`, `DisplayName`, `DisplayIcon`, `DisplayVersion`, `InstallLocation`, `Publisher`, `NoModify`, and `NoRepair` (no `EstimatedSize` when the payload rounds below one kilobyte), a quoted `UninstallString`, and an install path that resolves `#progfiles#` to `%ProgramFiles(x86)%`. The generated `uninstall.ini` log independently enumerated the same registry value set, and the generated uninstaller binary itself re-parses as a CreateInstall setup with no GEA archive. The installer's `addremoveext` estimated-size argument is compiled into the setup: `1` tells the runtime to use the archive summary size in kibibytes, another positive integer is a literal kibibyte value (Balabolka passes `56327`), and an empty or zero value writes no registry value. The `lunname` shortcut macro resolves at runtime from installer language strings (observed `Uninstall.lnk`), so it stays flagged as unresolved static evidence. Running a trial-built setup with `-s` still shows the full dialog sequence, consistent with `silentpar`-derived switch reporting.
