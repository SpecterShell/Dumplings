# Paquet Builder metadata model

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Runtime catalogs

`pbfprop.dat` is exposed as repeated five-line property records. The parser deliberately labels two columns `ObservedField1` and `ObservedField2` because their complete semantics have not been proven across builder generations. `ComponentVariable` and decimal `Flags` are retained. A non-divisible line count is malformed; the parser does not guess partial records.

`pblng.dat` supplies language names and LCIDs. `pbdlg.dat` supplies dialog identifiers. `pbremove.dat` proves that uninstaller machinery is packaged, but it does not prove a visible ARP row without an uninstall identity.

## Metadata projection

### Metadata precedence

Installed-package fields use explicit ownership evidence in this order: a script-selected or route-owned nested MSI, one literal uninstall registry row, one `UNINSTKEY` paired with `UNINSTALLINFO`, one literal modern uninstall-key suffix, then launcher identity for display fields only. Missing ProductCode is left unresolved.

### GINFOS program

Versions 2.7 through 2.9 store a Windows-1252 text program named `GINFOS`. The parser preserves the full text and every non-comment command with its line number. It projects literal `SET name TO "value"` assignments, `EXEC`, `EXECUTE`, and `EXECWAIT`, `CALLDLL ...*PBExecMSI`, `WRITEREG`, shortcuts, basic file operations, and uninstaller operations. Unknown expressions remain in `Expression` and are not evaluated as strings.

```text
SET DESTPATH TO "%PROGFILESDIR%\Paquet Builder"
SET UNINSTFNAME TO "%DESTPATH%\Uninst.exe"
SET UNINSTKEY TO "PaquetBuilderSetup89"
WRITEREG 4, "Software\Microsoft\Windows\CurrentVersion\Uninstall\PaquetBuilderSetup89", "DisplayName", "Paquet Builder 2.9", 0
UNINSTALLINFO
```

The comma splitter preserves quoted commas and doubled quote characters. Parsed execution records retain `RawArguments`, because flattening quote delimiters can otherwise hide the exact child command line. A `PBExecMSI` reference becomes nested-installer evidence only when its `%DESTPATH%`-relative path matches the sole MSI in the validated payload archive.

### Registry operations

Observed GINFOS root codes map as follows: `0` writes classes under HKCR, `2` writes HKCU, and `4` writes HKLM. Value type `0` is a string and `1` is a DWORD in verified programs. Unknown codes remain in `RootCode` or `TypeCode` and keep `WRITEREG` in the unsupported-command evidence.

The parser exposes all literal writes, including writes inside conditional blocks. ARP inference requires one unique uninstall-key suffix. Association projection recognizes literal extension, ProgID, command, icon, and protocol records through the shared registry-evidence model. The 2.9.5 and 2.9.6 fixtures therefore return `pbd`, `pbp`, and `pbr` file extensions.

### Deterministic variables

The resolver substitutes only one unique literal assignment and these source-backed directory values: `%PROGFILESDIR%` to `%ProgramFiles%`, `%LOCALAPPDATADIR%` to `%LOCALAPPDATA%`, `%APPDATADIR%` to `%APPDATA%`, and `%PBINSTALLSCOPEDIR%` when one scope is known. `%DESTPATH%` resolves only after one source-backed final destination is available. Cycles, conflicting assignments, dialog values, registry reads, and unknown percent variables return no resolved value.

`PBINSTALLSCOPE=0` is user scope and `PBINSTALLSCOPE=1` is machine scope in controlled modern builder output. Both literal values indicate a conditional or dual-scope package. A literal `DESTPATH` is converted to a manifest-safe path only when every variable is known.

### Classic controller metadata

The first Classic controller record carries setup title, application names, version text, uninstall display name, record counts, and text sizes. Later records provide complete installed destinations, shortcuts, registry writes, auxiliary paths, and execution commands. Registry roots use native Win32 handle constants `0x80000000` for HKCR, `0x80000001` for HKCU, and `0x80000002` for HKLM.

Classic `{app}` destinations are emitted relative to the extraction root. Other roots are preserved under `_destinations/<root>`. The controller does not store one source-backed absolute `{app}` value in the verified package, so `DefaultInstallLocation` remains unresolved even though every installed file can be mapped.

### Modern runtime metadata

The native scanner resolves imports or delay imports of `PBCore.dll`, `PBCore64.dll`, or `PBCoreA64.dll` and searches executable sections for literal `SetVar(name, value)` calls. It understands the verified x64 RCX/RDX call shape and x86 stack argument shape, bounded UTF-16 strings, direct and indirect IAT calls, simple register copies, and selected conditional moves. UPX-packed 3.0 and 3.2 launchers are reconstructed into the same mapped-PE input after bounded LZMA decoding, executable-call unfiltering, and relocation restoration. Their assignment output is byte-for-byte equivalent to scanning an externally unpacked reference during development.

The scanner also searches mapped PE data for one exact UTF-16 `Software\Microsoft\Windows\CurrentVersion\Uninstall\<suffix>` string. The suffix must contain no slash, backslash, variable, or control character. Arbitrary pointer arithmetic, dynamically assembled strings, external DLL results, and unsupported branch shapes remain outside the model.

### Setup runtime

#### Runtime phases

The exact engine differs by structural route, but verified packages follow the same broad sequence: initialize system and package variables, check privilege and existing-version conditions, collect dialog values, establish `DESTPATH`, extract or copy payload files, apply package operations, prepare uninstaller state, and optionally launch an application.

GINFOS preserves branch and label commands without executing them. Modern packages expose only bounded literal native call-site evidence. Static output therefore describes possible operations. A conditional package still needs VM evidence for the selected path.

#### Scope and elevation

Scope uses explicit evidence in this order: one literal `PBINSTALLSCOPE`, a unique ARP registry hive, `requireAdministrator`, nested MSI scope, or Classic machine-state writes. HKCU ARP proves user scope and HKLM ARP proves machine scope. A `requireAdministrator` manifest proves that the wrapper requires elevation but does not resolve a package that also contains distinct user and machine destination branches.

Classic 2.6 predates modern requested-execution-level manifests. Its verified complete controller writes files under Windows directories and values under HKLM, which proves machine scope. The incomplete Classic capture cannot supply that package catalog and remains unresolved.

#### Silent installation

WinGet has no built-in Paquet Builder switches. The published modern package syntax uses `/s`, but the parser suggests it only for Split3 artifacts with literal enabled `SILENT=1` call-site evidence. Historical 2.x GINFOS fixtures do not expose a source-backed command-line switch table, so their static result remains interactive-only and emits a manual-validation diagnostic.

```yaml
InstallerType: exe
InstallModes:
- interactive
- silent
InstallerSwitches:
  Silent: /s
```

Do not infer `/s` from family detection, PE strings, or a newer builder's documentation. Test the exact artifact in a VM when static evidence does not enable the mode.

#### Exit codes

Published package exit codes are `0` for success, `1` for decompression failure, `2` for cancellation, and `3` for an unexpected fatal error. None is an additional success code. A nested MSI can return its own process result through wrapper variables or helper calls, and that behavior requires testing when the wrapper's translation is not explicit.

#### Nested execution

`EXEC`, `EXECUTE`, and `EXECWAIT` records expose a path, argument string, remaining options, raw argument text, and source line. `CALLDLL` is opaque unless the first argument names the verified `PBExecMSI` helper. In that case, a `%DESTPATH%`-relative MSI path can select the sole matching archive entry for MSI parsing.

An MSI uninstall command such as `msiexec /X{GUID}` only records maintenance of an older package and does not prove that the current package is an MSI wrapper. Selection depends on an install action naming the archive entry.

#### File and uninstaller operations

The GINFOS model exposes `SHORTCUT`, `CREATEFOLDER`, `COPY`, `DELETE`, `DELFOLDER`, `WRITEF`, and `ADDUNCOM` records without executing them. `ADDUNCOM` describes work written into the generated uninstaller. `AUTOSC` and unsupported control-flow mechanics remain raw commands and produce a structured diagnostic.

#### VM validation

Use the shared VM workflow without restoring or restarting a VM that another task is using. Validate scope-specific ARP hives, registry view, final destination, generated uninstaller, exact silent switch, wrapper exit code, and nested process behavior. Compare static registry values after variable expansion; do not compare unresolved script expressions directly.

### Uninstaller and ARP

#### ProductCode meaning

For a generic EXE package, `ProductCode` is the visible uninstall-key suffix. It is not the PE product name, a runtime DLL name, or an arbitrary GUID found in payload data. When an MSI owns installation, ProductCode is the MSI ProductCode and `AppsAndFeaturesInstallerType` is `msi`.

#### Evidence routes

| Route | Accepted ARP identity |
| --- | --- |
| Classic 2.6 | One explicit uninstall registry record; none exists in the verified builder package |
| Cabinet 2.7 | Sole nested MSI for the verified wrapper route, or explicit script registry evidence |
| Legacy 2.8 | Sole nested MSI for the verified wrapper route, or explicit script registry evidence |
| Resource 2.9 | Script-selected MSI, one literal uninstall row, or one literal `UNINSTKEY` with `UNINSTALLINFO` |
| Split3 | One literal full uninstall-key path plus packaged uninstaller support |

The 2.9.1 fixture calls `PBExecMSI` for `Setup1.msi`. Its ProductCode and UpgradeCode come from that MSI. The 2.9.5 and 2.9.6 fixtures write HKLM `Software\Microsoft\Windows\CurrentVersion\Uninstall\PaquetBuilderSetup89` and return `PaquetBuilderSetup89`.

#### ARP values

When the selected uninstall row contains literal writes, the parser prefers its `DisplayName`, `DisplayVersion`, and `Publisher` over launcher version resources. `DisplayIcon` and `UninstallString` are resolved through deterministic variables such as `%DESTPATH%` and `%UNINSTFNAME%`. Unresolved dynamic values remain empty so they are not copied as invalid manifest paths.

`AppsAndFeaturesEntries` is emitted only when one source-backed ProductCode exists. A nested MSI entry carries MSI-owned display fields. A generic EXE entry carries the literal ARP tuple. The common WinGet optimizer may later remove redundant ProductCode, DisplayName, Publisher, or InstallerType values. The parser should still return the complete evidence.

#### Visibility and registry view

HKCU and HKLM establish scope. The current parser does not assign a 32-bit or 64-bit registry view to GINFOS root code `4`, because the script record does not encode a proven view and the launcher architecture alone is insufficient. VM comparison is required when a manifest depends on WOW6432Node placement.

`pbremove.dat` or `UNINSTALLINFO` proves uninstaller support. It does not by itself prove that the ARP row is visible. A future fixture with `SystemComponent`, disabled ARP, or conditional registry writes must preserve that distinction.

#### Unresolved cases

The complete Classic fixture has no uninstall row in its decoded registry catalog. The 2.7 non-MSI wrapper delegates to `setup.exe` and does not expose the child's ARP identity statically. The cached 3.0 and 3.2 launchers resolve `GDGSoftPB300` after their UPX/LZMA image is reconstructed and scanned through the ordinary native route. Dynamic or conditional uninstall-key construction still requires VM evidence.

### Evidence vocabulary

| Evidence | Establishes | Does not establish |
| --- | --- | --- |
| Structural route | Paquet Builder detection, container boundaries, decoder choice, and extraction method | Package behavior not represented by that route |
| Catalog record | An authored file, shortcut, registry operation, or execution record | Whether a conditional action runs on a particular machine |
| Literal GINFOS or `SetVar` evidence | Deterministic variables, ARP keys, associations, and nested execution | Values read from dialogs, the host registry, or external code |
| Nested MSI selected by structure or script | MSI ProductCode, UpgradeCode, ARP identity, and MSI-owned metadata | Wrapper scope when the MSI itself leaves scope conditional |
| VM comparison | Actual ARP hive/view, files, exit code, and selected route for that fixture | A generation-wide rule without matching static evidence |

The structural route always controls parser dispatch. PE product versions and capture dates are compatibility evidence and never override a validated layout.
