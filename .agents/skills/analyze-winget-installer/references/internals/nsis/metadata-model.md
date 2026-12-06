# NSIS metadata model

See the [family overview](overview.md) for supported formats and source references.

NSIS metadata is executable configuration plus script data. There is no product record equivalent to MSI's `Property` table or Inno Setup's setup header. A reader must distinguish runtime configuration from effects produced by commands.

## Binary structure

### Common header

The common header describes the compiled runtime route. Depending on build features, it can contain:

- runtime flags for details, progress, silent mode, auto-close, and directory UI;
- block descriptors;
- `InstallDirRegKey` root, key, and value pointers;
- language-table record size;
- callback addresses;
- installation-type masks;
- initial installation-directory and auto-append string offsets;
- uninstaller command strings and move-on-reboot data.

Some fields are omitted when a stub feature is disabled. Their physical offset therefore belongs to a complete header schema and does not map to a release-number threshold.

`InstallDir` is initial state. The script can later assign `$INSTDIR`, accept `/D=`, restore a previous path from the registry, or change it through a plug-in.

## Metadata projection

### Pages

A page record describes one step in the built-in wizard. Relevant fields include:

- dialog and window identifiers;
- page flags and caption/string offsets;
- pre, show, and leave callback addresses;
- page-specific parameters such as license text or directory variables.

Modern UI and custom-page macros configure these records and callbacks. Custom pages can call plug-ins and cannot be reconstructed from the page record alone.

### Sections

A section record contains:

- localized or literal name;
- flags such as selected, read-only, bold, or section group;
- installation-type membership;
- estimated size;
- command-table start and length.

Uninstall sections use the same command representation. Silent installation runs selected sections. It does not mean every section is selected.

### Functions and callbacks

Functions are command ranges reached through `EW_CALL`. Labels become jump addresses. Callback addresses are stored in the common header or page records. There is no serialized function-name table required at runtime after references have been resolved.

Decompiler-style names can sometimes be reconstructed from surrounding strings or generator patterns, but they are not authoritative runtime metadata.

### Command operands

Each opcode defines the meaning of its operands. Common operand domains are:

| Domain | Examples |
| --- | --- |
| String offset | Registry key, file path, process command, comparison operand |
| Variable index | Assignment target, stack output, API result |
| Command address | Jump, call, comparison true/false destination |
| Data offset | Compressed file or generated uninstaller data |
| Immediate integer | Registry root, flags, show mode, operation selector |
| Packed field | Shortcut attributes, registry type/view, message-box outcomes |

The same integer is meaningless without the selected opcode route. Reading every operand as a string offset produces plausible but false metadata.

### String expressions

NSIS does not serialize a general expression tree. It stores strings with inline control codes. Runtime expansion can insert:

- `$0` through `$9` and `$R0` through `$R9`;
- predefined variables such as `$INSTDIR`, `$OUTDIR`, `$EXEDIR`, `$LANGUAGE`, `$TEMP`, and `$PLUGINSDIR`;
- shell-folder values such as Program Files, AppData, Desktop, or Start Menu;
- language strings;
- escaped control characters.

Instructions such as `StrCpy`, `ReadRegStr`, `ReadEnvStr`, `IntOp`, and plug-in calls assign values used by later strings. A final path can therefore depend on control flow and target state.

### Variable layout generations

The stable public prefix is followed by predefined and compiler-private slots. Historical layouts differ:

```text
Common prefix: $0..$9, $R0..$R9, $CMDLINE, $INSTDIR, $OUTDIR,
               $EXEDIR, $LANGUAGE, $TEMP, $PLUGINSDIR

NSIS <= 2.03:  $HWNDPARENT=27, $_CLICK=28, private base=29
NSIS 2.04-2.25:$HWNDPARENT=27, $_CLICK=28, $_OUTDIR=29, private base=30
Current:       $EXEPATH=27, $EXEFILE=28, $HWNDPARENT=29,
               $_CLICK=30, $_OUTDIR=31, private base=32
```

The private `$_OUTDIR` slot is used by compiler-generated save/restore sequences. Applying current indexes to an old command stream corrupts path and plug-in register interpretation.

### Language model

The language block contains one fixed-size table per compiled language. A table holds a Windows language identifier, font/dialog data, built-in strings, and script-defined language string offsets.

The same registry command can resolve to a different `DisplayName` for each language. These are alternatives from one command path and do not represent several simultaneous ARP entries. Static tools can expose every literal alternative and preserve the language identifier.

ANSI outputs require a code page to convert bytes to Unicode. The byte stream does not always carry a complete encoding declaration. Language ID and compiler settings are evidence, but guessing the host code page is unsafe.

### Payload metadata

`EW_EXTRACTFILE` is the payload catalog used by the runtime. It identifies:

- output-name expression;
- data-block-relative offset;
- file timestamps;
- overwrite and error policy;
- in NSISBI, wide offsets and per-file CRC.

`SetOutPath` is compiled as `EW_CREATEDIR` with an update-output-directory flag. The effective extraction path is the current `$OUTDIR` plus the file operand. The same data offset may have several output aliases.

### Registry and installed-state metadata

Registry commands store root, key, name, data, type, and view flags. The runtime does not classify a write as ARP, protocol, or file association. Those meanings come from the target key:

- uninstall keys establish Apps & Features candidates;
- `Software\Classes` keys can establish protocols and file associations;
- application-specific keys remain raw registry evidence.

The script can also delete, enumerate, and read registry values. Reads can make later writes conditional on target-machine state.

### Nested execution metadata

`Exec`, `ExecWait`, and `ShellExec` carry a command or file plus arguments. The outer NSIS script can extract and launch an MSI, another EXE, a service helper, or the application itself. The command proves configured execution, but the child owns any effects not explicitly performed by NSIS.

### Generator evidence

electron-builder, Tauri, CPack, and other generators leave recognizable command sequences, defines expanded into literals, payload names, and plug-in calls. That evidence describes the source template and does not define a separate binary format. Generator classification should remain independent from edition and serialized ABI.

### Scripting and expressions

NSIS source looks imperative, but several apparent language features are compile-time transformations. A reader should first decide whether behavior was resolved by MakeNSIS, encoded as a core command, or delegated to native code.

#### Evaluation layers

```text
Preprocessor
  source inclusion, defines, macros, compile-time conditionals and commands

Compiler
  token parsing, file enumeration, string interning, command emission,
  label/function resolution, resource generation

Core runtime
  variables, stack, commands, jumps, callbacks, pages, sections

Plug-in runtime
  native DLL exports using the NSIS stack and API

Child processes and installed application
  outside the NSIS instruction model
```

Only the latter three can affect the target machine. Preprocessor and compiler behavior survives through emitted data; source-level names are stripped.

#### Preprocessor

The preprocessor handles `!define`, `!include`, `!macro`, `!insertmacro`, conditional directives, compile-time file operations, and commands such as `!system`, `!packhdr`, and `!finalize`.

This layer can generate script fragments, inspect build-machine state, invoke external tools, or transform the final executable. Its decisions are already committed in the shipped binary. Reconstructing the original macro expansion is usually unnecessary and often impossible.

#### Core instruction model

Runtime script is a flat command table. Functions, sections, callbacks, and labels refer to ranges or positions in that table.

```text
entry
+-- opcode
`-- six operands (stock) or eight operands (NSISBI)

control flow
+-- zero address: advance to next command
+-- nonzero address: one-based command destination
+-- call: execute destination until return
`-- abort/quit: terminate the affected path
```

Opcode numbering depends on stub configuration and edition. The command's arity and operand domains must validate after normalization.

#### Compile-time macro languages

LogicLib conditionals, Sections helpers, FileFunc, WordFunc, StrFunc, x64.nsh, WinVer.nsh, and MultiUser.nsh are include libraries. They expand to core commands and plug-in calls. For example:

- `${If}` becomes comparisons and jumps;
- `${RunningX64}` commonly becomes a System call or architecture macro sequence;
- MultiUser mode becomes token, registry, path, and shell-context branches;
- electron-builder and Tauri templates become ordinary commands plus bundled helper plug-ins.

The serialized installer has no separate LogicLib or MultiUser bytecode.

#### String control codes

Strings contain inline operators. The major routes are:

| Route | Language | Shell | Variable | Escaped literal |
| --- | ---: | ---: | ---: | ---: |
| NSIS 2 ANSI | `0xFF` | `0xFE` | `0xFD` | `0xFC` |
| NSIS 3 | `0x01` | `0x02` | `0x03` | `0x04` |
| Jim Park Unicode | `0xE003` | `0xE002` | `0xE001` | `0xE000` |

Use the profile's `StringRoute` for both expansion and variable discovery. Jim Park ANSI uses the NSIS 2 ANSI string format even though its command numbering differs. In ANSI strings an escape consumes one literal byte, while a variable or language reference consumes two bytes carrying seven bits each. In Park Unicode those references use 15 bits of a single UTF-16 code unit. A truncated operand must stop at the string terminator, even when another string follows it in the block.

String expansion is recursive. Language strings can contain variables and shell folders; assigned variables can later appear in registry or path strings. A reader needs depth and cycle bounds for malformed input.

#### Variables and registers

Public variables include `$0` through `$9`, `$R0` through `$R9`, and predefined paths/state. Compiler-private slots support generated sequences. All store text; integer commands parse and format text when needed.

State-changing commands include:

- `StrCpy`, `StrLen`, `StrCmp`;
- `IntOp`, `IntCmp`, `IntFmt`;
- `ReadRegStr`, `ReadEnvStr`, `ReadINIStr`;
- file and window query commands;
- `Pop`, `Push`, and `Exch`;
- plug-in returns.

Unknown values should propagate as unknown. Replacing an unresolved registry, environment, or plug-in result with an empty string can select a false branch.

#### Stack and calls

The NSIS string stack serves script functions and plug-ins. Script code pushes arguments before a call and pops results afterward. System.dll also keeps private register state for `System::Store` and marshals native call operands.

The stack is global runtime state. Static interpretation must preserve it across nested function calls and bound recursive or looping control flow.

#### Core conditions

Core comparisons can be simulated when both operands are known. Important details include:

- `StrCmp` can be case-sensitive or case-insensitive;
- `IntCmp` supports signed, unsigned, and 64-bit modes in current source;
- `IfFileExists` observes the target filesystem;
- flag tests read mutable silent, error, reboot, registry-view, and shell state;
- section tests observe mutable selection flags;
- window and process checks depend on runtime UI or external processes.

A condition based on unavailable target state has two reachable branches. A static reader should retain both effects or mark the result conditional.

#### Registry and filesystem expressions

Registry roots can be literal HKCU/HKLM or shell-context-sensitive. Registry view is an execution flag. File paths can depend on `$INSTDIR`, `$OUTDIR`, shell folders, previous registry state, architecture checks, and plug-in output.

The command table records what the program will attempt. Whether a file already exists, a registry value is present, access is permitted, or a reboot operation succeeds belongs to target-machine state.

#### Native plug-ins

The core plug-in call command identifies an extracted DLL and export. Arguments and return values use the stack and variables. Plug-ins can:

- call Windows APIs;
- create custom pages and windows;
- download files;
- launch processes or request elevation;
- read hardware, account, registry, or filesystem state;
- alter variables, flags, and control flow.

System.dll's call syntax describes native signatures and register bindings, so a small set of deterministic calls can be modeled. The same syntax can invoke any DLL, including an extracted vendor library. Static analysis must not equate a recognized System call string with safe or complete behavior.

#### Architecture and scope macros

Architecture and scope support is generally compiled from macros with no single header field. Useful evidence includes:

- PE requested execution level;
- `SetShellVarContext` and `SetRegView` operations;
- Program Files and AppData shell variables;
- UserInfo account-type checks;
- System calls such as `IsWow64Process2` and known-folder APIs;
- MultiUser initialization and mode setters;
- separate user/machine registry writes and paths.

The loader PE machine alone does not establish package architecture or scope.

#### Generator templates

electron-builder and Tauri publish source templates, which makes their compiled sequences suitable for source-backed recognition. A generator can still include custom macros and plug-ins. Detection should identify the standard template route and list deviations without assuming every installer built by the same tool has identical scope, architecture, or silent behavior.

### Identity domains

Several values are easily confused:

| Identity | Meaning |
| --- | --- |
| NSIS compiler release | The MakeNSIS release used to compile the script. It is not reliably serialized in every output. |
| Serialized ABI profile | String controls, variable indexes, command numbering, record width, and fork-specific framing that a reader can prove. |
| Executable-stub architecture | PE machine of the NSIS runtime process. |
| Application architecture | Payload and runtime path selected by the compiled script. |
| Script generator | electron-builder, Tauri, CPack, PortableApps.com, or another system that emits NSIS source. |
| Package version | Application version chosen by the publisher and usually written through script commands. |

The serialized ABI profile is the useful format identity. An exact compiler release must remain unknown when the binary does not preserve it.
