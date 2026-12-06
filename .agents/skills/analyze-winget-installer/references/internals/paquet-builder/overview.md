# Paquet Builder internals

This reference describes the Paquet Builder formats and runtime behavior consumed by Dumplings. Use the [Paquet Builder workflow](../../families/paquet-builder/workflow.md) for package analysis and WinGet manifest decisions.

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

### Current structural routes

| Route | Observed builder examples | Physical package | Metadata route | Extraction |
| --- | --- | --- | --- | --- |
| `ClassicResourcePackage` | 2.6 | GPacker control block followed by ZIP containing `SETUP.EXE` and `SETUP1.GAF` in complete media | Packed controller records | Installed GAF files from a readable controller and catalog |
| `CabinetPackageRuntime` | 2.7 examples | `ISFX` descriptor and bounded Microsoft Cabinet | XOR + `@GDG` + LZHUF named resources and `GINFOS` | Cabinet entries |
| `LegacyEmbeddedPeRuntime` | 2.8 example | `RCDATA/ENG` with MZ signature plus one 7z payload | XOR + safe `AP32`/aPLib named resources and `GINFOS` when present | 7z payload and runtime resources |
| `CompressedResourceRuntime` | 2.9.1, 2.9.5, 2.9.6 | outer `GP`/LZMA runtime plus one 7z payload | XOR + inner `GP`/LZMA named resources and `GINFOS` | 7z payload, decoded runtime PE, and raw encoded configuration when present |
| `SplitArchiveRuntime` | 3.0, 3.2, 3.6, 20.1, 21.0, and current fixture | optional UPX/LZMA launcher image plus independent payload and runtime 7z archives | bounded `PBCore.SetVar` call-site evidence and runtime data files | payload and runtime archives |

`PaquetBuilderFormatCatalog.psd1` stores these profiles. Add a new route only when a fixture proves a physical difference; a version-label difference alone is insufficient.

### Architecture

#### Producer and runtime layers

Paquet Builder compiles project data into a native Windows launcher. The launcher owns startup, command-line handling, elevation, dialogs, catalog interpretation, extraction, and uninstaller setup. Application files remain data until a catalog record maps them to an installed destination or an execution command starts them.

```text
builder project
`-- compiler
    +-- launcher PE
    +-- runtime engine
    +-- package program or controller
    +-- application payload
    `-- optional uninstaller and nested setup

launcher process
+-- identify physical generation
+-- initialize built-in variables
+-- evaluate package conditions and dialogs
+-- extract or copy selected files
+-- apply registry, shortcut, and file operations
+-- create uninstall support
`-- optionally execute packaged programs
```

Classic 2.6 delegates installed-file copying to a packed `SETUP.EXE` controller and an ordered `SETUP1.GAF` stream. Versions 2.7 through 2.9 carry a text `GINFOS` program in a compressed named-resource table. Version 3 and later compile equivalent behavior into the launcher and call exported `PBCore*.dll` functions. These representations are separate parser routes even when they implement similar user-visible behavior.

#### Identity domains

The launcher PE identifies the distributed executable and often carries the builder product name because the fixture is the Paquet Builder installer itself. Installed application identity can instead come from explicit uninstall registry writes, `UNINSTKEY` plus `UNINSTALLINFO`, a literal modern uninstall-key path, or a nested MSI that the package program installs. The parser does not substitute PE ProductName for ProductCode.

```text
launcher identity              installed-package identity
---------------------------    --------------------------------------
PE ProductName                 uninstall-key suffix
PE ProductVersion              nested MSI ProductCode and UpgradeCode
PE CompanyName                 ARP DisplayName, DisplayVersion, Publisher
requestedExecutionLevel        selected registry hive and scope
```

#### Container ownership

On the observed 2.7 and 2.8 routes, the parser uses a sole successfully parsed MSI as metadata evidence. On the 2.9 route, the archive helper still requires a sole MSI, and projection also requires a `GINFOS` `PBExecMSI` reference to that exact payload-relative path. Split archive media can carry MSI files as ordinary payload. The parser does not promote them to installed-product authority.

Runtime and payload archives in Split3 media are classified by content. An archive containing `pbfprop.dat` or `PBCore.dll`, `PBCore64.dll`, or `PBCoreA64.dll` is runtime material. The largest remaining validated 7z archive is the application payload. Physical order is not used as the classifier.

#### Trust boundaries

The outer file, every offset, every declared length, compressed data, decoded record count, resource name, destination path, and nested archive is untrusted. Detection requires mutually supporting structure; marker strings alone are insufficient. Parser output distinguishes direct records from runtime conclusions, and unknown numeric fields remain `ObservedField` values.

The parser never loads a recovered PE as an assembly, calls a packaged DLL, or executes setup code. Managed decoders receive bounded streams. Extraction resolves every output below the requested destination and applies collision policy only after a collision occurs.

#### Memory ownership

The installer is opened once for PE and generation-specific resource parsing. Large 7z, ZIP, cabinet, and GAF payloads are streamed through bounded ranges. The largest intentional in-memory objects are the mapped file-backed PE region used for native call-site scanning, a bounded configuration table, or one selected classic controller record set. Installer overlays are not materialized as one byte array.

### Format history

#### Classic 2.6

The oldest complete cached media uses named PE resources, a GPacker/LZHUF overlay control block, and a following ZIP. The ZIP contains a packed native setup controller and a GAF stream. The controller's zlib records provide package metadata, ordered installed-file descriptors, shortcuts, registry writes, auxiliary paths, and nested executions. Each file descriptor maps by index to one GAF member.

One older Wayback capture preserves enough structure to classify the route and verify the GPacker CRC but does not contain a complete ZIP central directory. It is retained as a truncation regression and is not treated as a second format.

#### Cabinet 2.7

Version 2.7 introduces `RCDATA/ISFX`, whose absolute offsets separate encoded configuration from a Microsoft Cabinet. The configuration is transformed with a 16-bit state cipher, begins with `@GDG`, and expands through the historical LZHUF decoder into named resources. `GINFOS` is a Windows-1252 package program. Verified fixtures include both a non-MSI wrapper and a cabinet carrying an MSI plus its external cabinet.

#### Legacy 2.8

Version 2.8 keeps `ISFX` but replaces the `@GDG` compressed configuration with a safe `AP32` frame around an aPLib bitstream. The expanded object is the same named-resource table and exposes the same `GINFOS` language. The application payload moves to a standard 7z archive, while `RCDATA/ENG` remains a complete PE runtime.

#### Resource 2.9

Version 2.9 compresses `RCDATA/ENG` itself. The outer `GP` header describes a raw-LZMA runtime PE and the size of a separately encoded package configuration. Applying the same package transform to that trailing range reveals an inner `GP`/LZMA frame whose output is the established named-resource table. Fixtures for 2.9.1, 2.9.5, and 2.9.6 share this framing.

The 2.9.1 builder installer invokes a packaged `Setup1.msi` through `PBExecMSI`, so that MSI owns ARP identity. The 2.9.5 and 2.9.6 installers instead define `UNINSTKEY=PaquetBuilderSetup89`, write a complete literal ARP row, register three file extensions, and generate their own uninstaller.

#### Split archives, 3.x through current

Version 3 and later append independent 7z archives for application files and runtime support. Runtime data files describe payload records, dialogs, languages, and the generated-uninstaller template. Package logic is native and is not stored as GINFOS text. The parser recovers bounded literal `SetVar` calls and uninstall-key strings from mapped PE code and data.

The cached 3.0 and 3.2 launchers wrap that native image with UPX version 13, Win32 format 9, UPX-style LZMA method 14, and executable filter `0x26`. The parser validates the UPX header and Adler-32 checksums, converts the two-byte LZMA properties, restores filtered calls and delta-coded relocations, rebuilds file-backed sections in memory, and then uses the same `SetVar` scanner as unpacked and later media. Both archived launchers resolve `UNINSTKEY=GDGSoftPB300` and `DESTPATH=%PROGFILESDIR%\Paquet Builder 3` without executing the UPX stub. Versions 3.6, 20.1, 21.0, and current media expose the mapped PE directly. Current builder media contains both user and machine scope paths, so a single `Scope` or `DefaultInstallLocation` is intentionally left unresolved.

#### Capture quality

Two historical responses are exactly 1,048,576 bytes and do not contain a complete supported package structure. The parser rejects them without weakening detection. Capture timestamps identify archived files; they do not identify builder versions. Duplicate captures with identical content do not create new format generations.

## Binary structure

[Container layouts and record framing](binary-format.md#binary-structure).

## Detection invariants

[Structural detection rules](parser-implementation.md#detection).

## Metadata projection

[Field sources and runtime evidence](metadata-model.md#metadata-projection).

## Bounds and malformed input

[Validation and extraction limits](parser-implementation.md#limits-and-gaps).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](parser-implementation.md#limits-and-gaps).

## Implementation mapping

[Plugin files and implementation entry points](parser-implementation.md#implementation-mapping).

## Representative fixtures

[Fixture coverage and regression evidence](parser-implementation.md#coverage).

## Source references

- [Paquet Builder package command line](https://www.installpackbuilder.com/help/automation-command-line/package-installer-command-line)
- [Archived download.installpackbuilder.com builder installers](https://web.archive.org/web/*/https://download.installpackbuilder.com/pbinst.exe)
- [Archived installpackbuilder.com builder installers](https://web.archive.org/web/*/http://www.installpackbuilder.com/files/pbinst.exe)
- [Archived gdgsoft.com builder installers](https://web.archive.org/web/*/http://www.gdgsoft.com/files/pbinst.exe)
- [Archived gdgsoftware.com x86 builder installers](https://web.archive.org/web/*/https://download.gdgsoftware.com/pb/pbinst.exe)
- [Archived files.gdgsoft.com builder installers](https://web.archive.org/web/*/https://files.gdgsoft.com/pb/pbinst.exe)
- [Archived gdgsoftware.com x64 builder installers](https://web.archive.org/web/*/https://download.gdgsoftware.com/pb/pbinst64.exe)
- [aPLib format documentation](https://documentation.help/aPLib/general.html)
- [aPLib decompression API documentation](https://documentation.help/aPLib/decompression.html)
