# NSIS architecture

See the [family overview](overview.md) for supported formats and source references.

NSIS is a compiler and a small installer operating system. MakeNSIS converts a script into data tables and instructions, attaches them to a precompiled runtime stub, and writes one executable. The runtime later interprets those instructions against Windows.

## Parsing behavior

### Compiler targets and stubs

Current official source defines four target families:

| Target | Character mode | Runtime process |
| --- | --- | --- |
| `x86-ansi` | ANSI | 32-bit x86 |
| `x86-unicode` | UTF-16LE | 32-bit x86 |
| `amd64-unicode` | UTF-16LE | 64-bit x64 |
| `arm64-unicode` | UTF-16LE | 64-bit ARM64 |

The compiler loads the matching stub and compiles strings and plug-ins for that target. Older official releases normally used x86 stubs. Jim Park's fork added a Unicode line before Unicode became part of official NSIS. NSISBI changes file and command widths to support larger payloads and optional external media.

A script may still install binaries for another architecture. `$PROGRAMFILES64`, `RunningX64`, `IsNativeARM64`, `SetRegView`, System plug-in calls, and generator- specific macros can select payloads independently from the stub's PE machine.

### Stub configuration is part of the ABI

`Source/exehead/config.h` controls runtime features. Many command enumeration and header fields are guarded by compile-time definitions. Official release stubs use known configurations, but a custom-built stub can:

- omit command families and therefore shift later opcode numbers;
- omit pages, background-font data, callbacks, uninstall support, or logging;
- include logging or fork-specific commands;
- change the target pointer width;
- reorder opcodes deliberately, as permitted by `fileform.h`.

This means a release number alone cannot select every custom layout. A reader must validate command arity, block boundaries, string controls, and record consumption after choosing a profile.

### Runtime state

The executable runtime maintains one process-wide state containing:

- the loaded common header and block pointers;
- predefined variables and user registers;
- the string stack used by functions and plug-ins;
- execution flags such as silent mode, errors, registry view, and shell context;
- the active page, section, callback, and instruction position;
- handles for the executable data block and, in NSISBI, external data;
- progress, logging, reboot, and quit state.

The instruction engine in `exec.c` reads one fixed-width command record at a time. Operands are integers whose meaning depends on the opcode: string-table offset, variable index, one-based jump address, data-block offset, packed flag, registry root, or immediate value.

### Pages, callbacks, and sections

Pages define the user-interface route. A page record can reference pre, show, and leave callbacks. The common header references lifecycle callbacks such as `.onInit`, `.onInstSuccess`, `.onInstFailed`, and `.onUserAbort` when the stub was built with callback support.

Sections contain code start and length values. The install thread executes the selected sections in order. Silent mode removes the standard UI but still runs callbacks and selected section code. A script or plug-in can therefore remain interactive even when `/S` is present.

### Plug-in architecture

Plug-ins are native DLLs compiled for the stub architecture. The script compiler emits operations that initialize `$PLUGINSDIR`, extract a DLL, and call an export. Plug-ins receive an NSIS API structure, variable storage, and the string stack. They can call Windows APIs or change installer state without a dedicated NSIS opcode.

Common include files such as LogicLib compile to ordinary jumps and comparisons. System, UserInfo, nsExec, UAC, MultiUser helpers that call native DLLs cross the plug-in boundary. Static analysis can emulate a proven subset, but arbitrary exports remain native code.

### Process and privilege topology

NSIS itself does not impose one package scope. The PE requested-execution-level, MultiUser logic, UserInfo/System calls, shell context, registry roots, and target paths determine the result.

```text
asInvoker stub
+-- user path + HKCU writes -> user installation
`-- script may request or invoke elevation through a plug-in

requireAdministrator stub
`-- elevated process, normally machine paths and HKLM writes

highestAvailable stub
`-- behavior depends on token and consent
```

An x86 process can write the 32-bit or 64-bit registry view. Registry view does not establish payload architecture.

### Compiler and output

MakeNSIS is a source compiler. It does not place the `.nsi` text in the output as the installation program. It preprocesses and parses the text, emits command and metadata records, compresses payload data, and appends the resulting archive to a selected executable stub.

#### Source processing stages

```text
.nsi source and included .nsh files
        |
        v
preprocessor
  !define, !include, !macro, !insertmacro, conditionals,
  compile-time file operations, !system, !packhdr, !finalize
        |
        v
token parser
  attributes, pages, sections, functions, labels, commands
        |
        v
intermediate build state
  headers, pages, sections, entries, strings, languages,
  installer payload, uninstaller payload, PE resources
        |
        v
address resolution and optimization
        |
        v
stub customization + archive assembly
```

Preprocessor effects do not survive as runtime instructions. A macro invocation survives only through the commands, strings, and files it emitted.

#### Command emission

Each runtime command becomes one `entry` record. The first integer is an opcode. The remaining integers are opcode-specific operands. The compiler interns text in a shared string table and writes offsets into entries. Immediate integers are also represented through the compiler's integer-string encoding where the runtime expects a string expression.

Labels, functions, callbacks, page handlers, and section code are first recorded symbolically. `resolve_coderefs` converts them to one-based instruction addresses before headers are serialized. Runtime jump value zero means fall through; nonzero values are converted back to a zero-based table position by subtracting one.

Conditional include libraries do not add a second bytecode language. LogicLib, Sections.nsh, MultiUser.nsh, x64.nsh, and similar helpers emit ordinary NSIS commands and plug-in calls.

#### Strings and language data

The compiler deduplicates strings where allowed and encodes variables, shell folders, language references, and escaped characters as control sequences. ANSI and Unicode targets use different code-unit widths. NSIS 2, official NSIS 3, and Jim Park Unicode use different control values and packed-number rules.

Localized strings are placed in per-language tables. A negative command string offset identifies a language-table slot in place of the global string block. Language files also provide built-in runtime text used by standard pages and errors.

#### Page and section construction

Page declarations produce page records with dialog IDs, flags, captions, and callback addresses. PageEx and Modern UI macros configure the same underlying records and resources.

Section declarations produce section records containing the section name, selected flags, installation-type masks, size, command start, and command count. Functions are command ranges referenced by call operands and callback fields. They do not have a separate serialized instruction format.

#### Payload catalog and deduplication

`File` commands enumerate source files at compile time. Each emitted extraction entry stores the destination string, data-block offset, timestamps, overwrite policy, and related flags. Multiple extraction commands may refer to the same compressed data offset when the compiler deduplicates payload bytes.

The active compressor determines physical framing:

- non-solid output stores independently framed items;
- solid output compresses the logical header and data block as one stream;
- stored output copies bytes without a codec;
- NSISBI can use wider offsets, multithread-wrapper blocks, or external data.

The standard compressor choices are zlib, BZip2, and LZMA. Current NSIS source also contains target- and branch-specific additions; a reader must identify the actual framing and never infer it from a script string.

#### Common-header construction

`PrepareHeaders` serializes the current build state in block order:

```text
common header
+-- block descriptors
+-- pages
+-- sections
+-- entries
+-- strings
+-- language tables
+-- control colors
+-- optional background font
`-- data-block descriptor
```

Block descriptors are serialized as offsets plus counts or byte sizes. The runtime later adds the decompressed-header base to convert serialized offsets into memory pointers. Pointer width follows the selected executable target.

#### Executable-stub preparation

Before writing output, the compiler loads the target stub and applies authored PE settings. These can include:

- installer and uninstaller icons;
- requested execution level and compatibility manifest;
- version resources;
- standard and custom dialogs;
- bitmaps and fonts;
- checksums, subsystem, and security-related PE fields;
- a post-build header transform requested through `!packhdr`.

`!packhdr` allows an author to transform the stub after compilation. The runtime still needs to locate its archive, but a transformed or outer-packed PE can make the nearby-stub layout differ from stock output.

#### Uninstaller construction

Installer and uninstaller compilation states are separate. Uninstall sections, functions, callbacks, strings, and payload form a second logical archive. The compiler prepares an uninstaller stub and stores the generated bytes in the installer data block. The runtime `WriteUninstaller` command writes those bytes to the requested target path.

The application uninstall key is not generated by this build step. The script must emit registry commands that create it.

#### Final file assembly

For standard single-file output, assembly is approximately:

```text
customized executable stub
firstheader
packed logical header
payload data block
optional CRC32
```

The archive start is normally padded to a 512-byte boundary. Embedded and outer-wrapper arrangements can place a complete NSIS PE inside a resource or another file. Archive discovery therefore validates the surrounding PE and all declared ranges without relying on a raw `NullsoftInst` scan alone.

#### What compilation removes

The output usually cannot recover:

- comments and original source formatting;
- macro names and include boundaries;
- original labels after address resolution;
- symbolic expressions that compiled to immediate operations;
- source paths for payload files;
- an exact compiler release when ABI-compatible releases emitted the same data;
- behavior hidden inside native plug-ins.

Static analysis reconstructs the runtime program and cannot recover the original `.nsi` file.

### One installer contains a runtime and a program

NSIS does not serialize a declarative package manifest. It compiles most script statements into a compact instruction table interpreted by a purpose-built Windows executable. Product identity, scope, architecture selection, payload names, and uninstall behavior are therefore program effects.

```text
Compiled installer.exe
+-- PE executable stub
|   +-- Windows entry point and NSIS runtime
|   +-- dialogs, icons, manifest, and version resources
|   `-- optional custom or vendor resources
`-- NSIS archive
    +-- first header and archive bounds
    +-- compressed logical header
    |   +-- common header
    |   +-- block descriptors
    |   +-- pages and sections
    |   +-- compiled commands
    |   +-- strings and language tables
    |   `-- colors, fonts, and data-block descriptor
    +-- compressed or stored payload data
    `-- optional archive CRC
```

The stub is selected at build time. Current official source can target x86 ANSI, x86 Unicode, AMD64 Unicode, or ARM64 Unicode. Its PE machine identifies the runtime process and may differ from the installed application. Script code can select different payloads for different Windows architectures.

### Build-time and run-time models

NSIS has distinct evaluation layers:

```text
Compile time
+-- preprocessor directives, includes, macros, and defines
+-- script tokenization and validation
+-- labels and function/section address resolution
+-- source-file enumeration and payload compression
`-- PE resource and archive assembly

Runtime initialization
+-- command-line switches and uninstaller marker handling
+-- first-header, range, compression, and CRC processing
+-- common-header and language-table initialization
+-- predefined variables and shell-folder state
`-- .onInit, page, and other callbacks

Installation
+-- page callbacks or silent route
+-- selected section command ranges
+-- file, registry, shortcut, INI, process, and plug-in operations
+-- generated uninstaller creation
`-- script-authored Apps & Features registration

First application run
`-- outside NSIS; the application may add more associations or state
```

Macros such as LogicLib and MultiUser disappear during compilation. Their output is ordinary command records and jumps. Native plug-ins do not disappear: the archive contains the plug-in DLL and commands that extract and invoke it.

## Metadata projection

### Main components

```text
Authoring installation
+-- makensis.exe / makensisw.exe
+-- Include/*.nsh macros and language files
+-- Plugins/<architecture>/*.dll
+-- Stubs/<target>/*.exe
`-- compressor implementations

Shipped installer
+-- selected executable stub
+-- customized PE resources
`-- serialized archive and payload

Target machine
+-- NSIS runtime process
+-- extracted plug-ins in $PLUGINSDIR
+-- generated uninstaller
`-- files, registry entries, shortcuts, INI state, and child processes
```

MakeNSIS owns compilation. The stub owns command-line handling, user interface, decompression, instruction execution, plug-in loading, and uninstaller startup. The installed application is not part of the NSIS runtime unless the script launches it.

### Installer and uninstaller relationship

Installer and uninstaller use the same runtime architecture. During compilation, MakeNSIS builds a separate uninstall command/header/data set and stores it in the installer data block. `WriteUninstaller` asks the runtime to combine the prepared uninstaller stub and data into a new executable.

The uninstaller can copy itself to a temporary location before removal. The internal `_?=` argument preserves the original installation directory across that restart. The uninstall program still executes compiled NSIS commands. It does not replay a general transaction log.
