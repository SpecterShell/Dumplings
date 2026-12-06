# NSIS setup runtime

See the [family overview](overview.md) for supported formats and source references.

The shipped executable contains the setup engine. It does not start a separate generic installer service. Startup, UI, decompression, command execution, and uninstaller generation happen in the selected NSIS stub process unless the script explicitly launches or delegates to another process.

## Binary structure

### Archive discovery and loading

The runtime locates its first header after the executable image, validates the signature and lengths, and establishes the archive and data-block ranges. It then applies the selected CRC policy and decompresses the logical header.

`loadHeaders` converts serialized block offsets to memory pointers and exposes the pages, sections, entries, strings, languages, and data block to the rest of the runtime. A malformed offset can otherwise become an arbitrary pointer, so a static reader must validate every range before reproducing this relocation.

## Parsing behavior

### Process startup

`NSISWinMainNOCRT` initializes process state, reads the complete command line, sets predefined executable variables, and applies runtime hardening and Windows compatibility behavior compiled into the stub.

The runtime distinguishes installer and uninstaller archives through first- header flags. Uninstallers can restart from a temporary location so the original uninstaller and installation directory can be removed safely.

### Command-line processing

Stock runtime switches include:

| Switch | Runtime effect |
| --- | --- |
| `/S` | Enables silent mode. It is case-sensitive. |
| `/NCRC` | Skips a non-forced archive CRC check. |
| `/D=<path>` | Overrides `$INSTDIR`; it must be the last command-line argument. |
| `_?=<path>` | Internal uninstaller original-directory handoff. |

The rest of the command line remains available through `$CMDLINE`. Scripts and plug-ins can parse arbitrary private switches. `/S` suppresses stock pages. It does not neutralize `MessageBox` without `/SD`, custom plug-in windows, child process UI, or script logic that intentionally changes silent state.

`GetParameters`-style macros usually remove the executable token before parsing private options. The runtime applies a trailing `/D=` value before `.onInit`, so callbacks and sections see the overridden `$INSTDIR` in place of the compiled default.

### Language initialization

The runtime selects one compiled language table using command-line, previous, system, or language-selection behavior configured by the script. It initializes caption, button, error, page, and script-defined strings from that table.

ANSI stubs interpret string bytes through their configured or system code-page behavior. Unicode stubs use UTF-16LE. The selected language table affects every negative string operand and can change ARP values written by the same command.

### Predefined state

Before script callbacks run, the runtime establishes values such as:

- `$EXEPATH`, `$EXEFILE`, and `$EXEDIR` where supported by the variable layout;
- `$CMDLINE`, `$LANGUAGE`, and `$TEMP`;
- initial `$INSTDIR` from the common header and `/D=`;
- shell-folder context and registry view;
- silent, error, reboot, and UI flags.

`InstallDirRegKey` can replace the initial installation path with a value from a previous installation. This target-machine lookup is dynamic even though its root, key, and value-name pointers are serialized.

### Callback lifecycle

The exact callback set depends on stub features. A normal installer can run:

```text
startup
`-- .onInit
    +-- .onGUIInit
    +-- page pre/show/leave callbacks
    +-- .onVerifyInstDir
    +-- section code
    +-- .onInstSuccess or .onInstFailed
    `-- .onGUIEnd
```

User cancellation can invoke `.onUserAbort`. Component selection can invoke `.onSelChange`, and reboot failure can invoke `.onRebootFailed` when those features are compiled into the stub.

Silent mode skips normal page navigation but does not skip initialization or selected sections. Callback code can exit, abort, alter section flags, change scope, or invoke native code.

### Page runtime

`Ui.c` creates standard dialogs from compiled resources and page records. For each page, the runtime can run a pre-callback, create/show the page, then run a leave callback. A callback return value can skip a page or block navigation.

Custom pages are usually implemented through nsDialogs or older InstallOptions plug-ins. Their controls and event behavior are native plug-in effects; the NSIS archive holds no complete declarative page schema.

### Section selection and installation

Sections carry flags and installation-type membership. The install thread walks selected section records and executes each command range when component-page support is compiled into the stub. Feature-stripped stubs compile that guard out and execute every section. Commands can change the current install type or later section flags, so initial selection is not always final.

The interpreter uses one-based command addresses for calls and jumps. It shares variables, stack, flags, registry view, shell context, and file handles across commands. A call returns when `EW_RET` is reached; abort, quit, and errors follow opcode-specific runtime rules.

### File extraction

`EW_CREATEDIR` can create a directory and update `$OUTDIR`. `EW_EXTRACTFILE` opens the selected data record, applies overwrite and timestamp policy, decodes it, and writes the destination relative to current output state.

Recursive `File` instructions can save the parent in `$_OUTDIR`, visit several sibling directories, then restore the parent. Treat `$OUTDIR` (register 22) and the saved register as independent. The catalog puts the latter at 31 in current layouts and 29 in the legacy 2.04-2.25 layout. The oldest layout has no private saved register.

Solid archives must be decoded in stream order. Non-solid archives can seek to individual framed records. NSISBI can read an external data file or a sequence of independently compressed multithread blocks.

The extraction command may ignore selected errors or continue after prompting. Static extraction should instead return deterministic integrity and bounds errors. It must not reproduce interactive ignore behavior.

### Native plug-ins and child processes

The runtime extracts a plug-in DLL to `$PLUGINSDIR`, pushes arguments on the NSIS stack, calls an export, and receives results through stack and variable state. System.dll can invoke arbitrary native APIs. UAC and MultiUser implementations can start another process or coordinate elevated and unelevated instances.

The common `nsProcess` plug-in pops a process name and pushes a numeric result. `_FindProcess` returns `0` for a match and `603` when no process matches. Installers often place this call in a retry loop before replacing application files.

`Exec`, `ExecWait`, and `ShellExec` can transfer responsibility to another installer. The outer runtime knows the command and, for waiting calls, an exit status. It does not know the child's registry or filesystem effects.

### Electron-builder elevation paths

electron-builder's assisted dual-scope template requests a user token (`RequestExecutionLevel user`, compiled as `asInvoker`). Its all-users selection, machine installation directory, HKLM registration, and elevation logic are separate script effects. `allowElevation: false` removes a preprocessor define used by the custom scope page, causing `EnableWindow <all-users-control> 0` and a `(must run as admin)` label when the process is unelevated. The build option survives indirectly as command and string evidence with no serialized Boolean configuration field.

The GUI page and silent install section have different control flow:

```text
assisted dual-scope .onInit
+-- /allusers    -> hasPerMachineInstallation=1, hasPerUserInstallation=0
+-- /currentuser -> hasPerMachineInstallation=0, hasPerUserInstallation=1
`-- no override -> previous registry state / compiled default

interactive scope page (skipped by /S)
+-- unelevated + allowElevation=false -> disable all-users radio button
`-- selected / forced all-users route -> UAC_RunElevated if not admin

silent install section (22.14.9 fix and inspected later templates)
+-- machine flag + silent + not admin -> UAC_RunElevated, outer process Quit
`-- already admin                    -> select all-users context, install
```

The silent block was added by commit `661a6522520e9ea59549cb7e18986fcfb58e873a` and released in 22.14.9. It is absent from the inspected 19.0.0, 20.0.0, and 22.14.8 install sections. Its condition does not inspect `MULTIUSER_INSTALLMODE_ALLOW_ELEVATION`. The machine flag can come from an existing HKLM installation or an explicit `/allusers` argument, so the block also applies to fresh installs that force machine scope. A custom script or another intermediate template can differ; these observations do not establish a universal version-only rule.

The bundled UAC include encodes `UAC_RunElevated` as `UAC::_ 0`; `UAC_IsAdmin` and `UAC_IsInnerInstance` use the same export with operation values `2` and `3`. Interpret the stack argument and reachable call site; looking only for an export named `RunElevated` or the presence of `UAC.dll` is insufficient. Elevation starts another installer instance and the outer instance may quit after the child returns.

Static machine-scope metadata simulation follows a successful elevated installation path. Its HKLM effects establish that path's ARP identity, but do not establish that an unelevated invocation can reach it. Keep GUI enablement, scope support, token requirements, and silent self-elevation as separate evidence. The authoring decision and exact VM checks belong in [NSIS scope and silent behavior](../../families/nsis/scope-and-silent.md#electron-builder-elevation).

### Reboot and exit state

The script can request reboot, set an exit code, abort a code segment, or quit. File operations can schedule work for reboot. Runtime and plug-in errors affect the error flag and can alter branch behavior.

The final process exit code is script- and path-dependent. A parser cannot infer every success code from installer type alone when `SetErrorLevel`, child process results, or native plug-ins participate.

## Metadata projection

### Registry, files, and shell effects

Core opcodes can create/delete files and directories, copy or rename files, write/read/delete/enumerate registry entries, write/read INI files, and create shortcuts. Registry and shell context flags select user versus machine roots and 32-bit versus 64-bit views.

`ReadEnvStr` compiles its name as `%NAME%`, expands it, and reports an error with an empty destination when the token remains unchanged. `ExpandEnvStrings` uses the same opcode but preserves unknown tokens in surrounding text. Missing or incompatible registry values and missing INI values also clear the destination and increment `exec_error`, so a following `IfErrors` can change execution.

The runtime does not journal every action for automatic rollback. Script authors write explicit uninstall commands, often alongside install commands or in separate uninstall sections.

### Uninstaller and ARP

NSIS supplies the mechanism that builds and writes an uninstaller, but it does not automatically create a Windows uninstall registry entry. The script or a script generator chooses the key, values, registry root, view, and visibility. For static analysis, those explicit commands are the authoritative source of Apps & Features evidence.

#### Installer and uninstaller programs

MakeNSIS compiles installer and uninstaller code into separate logical programs. Uninstaller functions use the `un.` namespace, and an uninstall section belongs to the uninstaller program. The compiler maintains separate pages, sections, entries, strings, language tables, and header state for these programs.

`WriteUninstaller` emits an `EW_WRITEUNINSTALLER` command in installer code. At build time, MakeNSIS also constructs the uninstaller image and appends it to the installer data block. The runtime command writes that prepared image to the script-selected path. It does not compile an uninstaller on the target machine.

```text
Installer archive
+-- installer common header and command stream
+-- ordinary payload records
`-- prepared uninstaller image
    +-- copied and resource-adjusted NSIS PE stub
    +-- first header with FH_FLAGS_UNINSTALL
    +-- uninstaller common header and command stream
    `-- uninstaller payload and optional CRC
```

If uninstaller code exists but `WriteUninstaller` is never used, MakeNSIS warns that no uninstaller will be created. If `WriteUninstaller` is used without an uninstall section, compilation fails.

#### Uninstaller startup

The uninstaller first header has `FH_FLAGS_UNINSTALL` set. At startup, the same NSIS runtime recognizes this flag and enters uninstaller mode. The generated header contains strings equivalent to:

```text
child path: $TEMP\Un.exe
child command: "$TEMP\Un.exe" $0 _?=$INSTDIR\
```

The initial process can copy itself to a temporary path and start the child so the installed uninstaller and installation directory can be removed. `_?=` is an internal handoff that supplies the original installation directory and must not be confused with a public unattended-uninstall switch.

`/S` enables the stock silent route for an uninstaller too. Script code and native plug-ins can still show UI, reject silent operation, or require custom parameters.

#### Apps & Features key ownership

NSIS has no built-in product database comparable to MSI. A typical script writes to one of these locations:

```text
HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\<key>
HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\<key>
```

The `<key>` is the practical ProductCode used for WinGet matching. It may be a GUID, an application name, a generator-defined identifier, or a value assembled at runtime. NSIS does not require a GUID and does not append a fixed suffix.

Common values include:

| Value | Meaning |
| --- | --- |
| `DisplayName` | Displayed application name. It may resolve differently by language. |
| `DisplayVersion` | Displayed version, which can differ from the package or PE version. |
| `Publisher` | Displayed publisher. |
| `InstallLocation` | Installed directory when the script chooses to publish it. |
| `UninstallString` | Interactive uninstall command. |
| `QuietUninstallString` | Unattended uninstall command when the publisher supplies one. |
| `DisplayIcon` | Icon command or path. |
| `SystemComponent` | A DWORD value of `1` hides the entry from normal Apps & Features enumeration. |
| `WindowsInstaller` | A value of `1` makes Windows and WinGet treat the entry as MSI-owned; normal NSIS entries omit it. |

Other values such as `NoModify`, `NoRepair`, estimated size, URLs, comments, and install date are conventional shell metadata. They do not change the identity of the uninstall key.

#### Registry roots and views

`SetShellVarContext current` or `all` controls the `SHCTX` pseudo-root and shell folders. At runtime, `SHCTX` resolves to HKCU or HKLM. `SetRegView 32|64` changes the registry view used by compatible operations. Explicit `HKCU`, `HKLM`, `HKCU32`, `HKCU64`, `HKLM32`, or `HKLM64` operands bypass part of that context.

This distinction matters:

- HKCU versus HKLM is scope evidence.
- The 32-bit versus 64-bit registry view is not application-architecture evidence. A 32-bit stub can install 64-bit payloads and write the 64-bit view.
- A script can write more than one uninstall key, including architecture- or scope-specific alternatives.

The parser must therefore evaluate shell context, registry view, architecture branches, and scope branches together without assigning every write to the stub's PE architecture.

#### Localized values

An uninstall command can reference a language string. The command record stays the same while `DisplayName`, `Publisher`, or another value resolves differently for each language table.

```text
EW_WRITEREG
`-- data operand -> language string reference
    +-- English: Product Name
    +-- Chinese: 产品名称
    `-- German: Produktname
```

These alternatives describe one registry write under different runtime languages. They should be preserved as localized evidence without collapsing to an arbitrary first string or treating them as several unconditional ARP entries.

#### Visibility and delegated ownership

A visible ARP entry requires a reachable uninstall-key path and useful display values, without a reachable `SystemComponent=1` assignment for that same entry. Scripts can hide one key and publish another. They can also extract and execute an MSI or another EXE that owns the visible entry.

The presence of `WriteUninstaller` alone does not prove that the outer NSIS installer writes ARP. Conversely, an NSIS installer can write an ARP entry even when it does not write an NSIS uninstaller. Static analysis should correlate the registry key, values, visibility, and execution path.

#### Upgrade and maintenance behavior

NSIS does not prescribe upgrade semantics. Common script strategies are:

- reuse the same uninstall key and overwrite its values;
- run the previous uninstaller before installing;
- install side by side under a versioned key;
- let a generator or application-specific updater handle replacement;
- delegate installation and maintenance to a nested MSI or EXE.

An uninstall key is therefore identity evidence and does not prove in-place upgrade support. `UpgradeBehavior` still needs script, feed, or VM evidence.

#### Protocols and file extensions

Scripts commonly register protocols and file extensions through `WriteRegStr`, using HKCR or `Software\Classes` under HKCU/HKLM. Literal class, ProgID, command, and icon writes can be projected statically. A bare extension key without a literal ProgID is incomplete evidence because application code may finish the association on first run.

#### Static-analysis boundary

Direct `EW_WRITEREG` commands with resolvable strings are strong evidence. Values obtained from registry reads, command-line parsing, native plug-ins, downloaded files, child processes, or application first run remain conditional or opaque. The runtime does not expose a declarative list of final registry state.
