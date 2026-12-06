# Paquet Builder workflow

## When to use

Use this workflow after structural analysis identifies Paquet Builder. Author the outer package as `InstallerType: exe` because Paquet Builder is a generic EXE family (there is no dedicated WinGet installer type).

## Detection

Use [static installer analysis](../../workflows/installer-analysis.md#2-run-static-analysis) to route the file. `Test-PaquetBuilder` accepts a validated family structure (a product string alone is insufficient). A positive result can describe an incomplete Classic envelope without a readable ZIP or GAF. Split-archive detection uses validated archive roles even when branding is absent or native metadata scanning fails. See the [detection rules](../../internals/paquet-builder/parser-implementation.md#detection).

<a id="binary-structure"></a>
<a id="step-1-parse-once"></a>

## Static analysis

Read the [Paquet Builder internals](../../internals/paquet-builder/overview.md) for structural routes and runtime evidence. Call `Get-PaquetBuilderInfo` once and reuse the result.

```powershell
$Info = Get-PaquetBuilderInfo -Path $InstallerPath
$Info | Select-Object StructuralRoute, FormatGeneration, DisplayName, DisplayVersion, Publisher, ProductCode, UpgradeCode, Scope, SupportedScopes, DefaultInstallLocation, DisplayIcon, UninstallString, RequestedExecutionLevel, SupportsSilentInstallation, InstallerSwitches, InstallModes, AppsAndFeaturesEntries, PackageConfiguration, PackageScript, RegistryWrites, Shortcuts, FileOperations, UninstallOperations, Diagnostics, UnresolvedFields
```

<a id="step-2-follow-the-structural-route"></a>

### Follow the structural route

For Classic media, check `ClassicCatalog` and the extraction diagnostics separately from `ClassicEnvelope` before depending on `InstalledFiles`. A readable catalog can establish registry and association evidence without proving the absolute `{app}` destination or a visible uninstall key.

For the cabinet and resource routes, review `PackageConfiguration`, `PackageScript`, and `NestedMsiPath`. A configuration error can leave the family and payload identifiable. An invoked non-MSI child requires separate analysis; use the [wrapper workflow](../../workflows/wrapper-installers.md). For split archives, inspect `CompiledVariableAssignments` and `RuntimeCatalog` before using the returned silent, scope, or destination suggestions. Compiled literals are not a full native-code trace.

<a id="step-3-extract-only-the-needed-group"></a>

### Extract only the needed group

```powershell
[IO.FileInfo[]]$PayloadFiles = Expand-PaquetBuilderInstaller -Path $InstallerPath -DestinationPath $DestinationPath -ArchiveKind Payload -CollisionAction Rename
[IO.FileInfo[]]$RuntimeFiles = Expand-PaquetBuilderInstaller -Path $InstallerPath -DestinationPath $DestinationPath -ArchiveKind Runtime -CollisionAction Rename
```

The extractor returns written `FileInfo` objects. Use `-Name` to select files or `-ArchiveKind All` to write separate `Payload` and `Runtime` trees. For the GP resource route, `ENG.exe` is the decoded runtime and `ENG.tail.bin` is the encoded configuration, if present. `RuntimeFiles` does not list every RCDATA export. Use a fresh output directory: scratch cleanup does not roll back public output. See the [extraction contract](../../internals/paquet-builder/parser-implementation.md#extraction).

## Manifest shape

For a verified silent-capable artifact:

```yaml
InstallerType: exe
InstallModes:
- interactive
- silent
InstallerSwitches:
  Silent: /s
  SilentWithProgress: /s
```

<a id="step-4-author-switches-and-modes"></a>

## WinGet defaults and overrides

Generic EXE has no Paquet Builder defaults. Use `SupportsSilentInstallation` and `InstallerSwitches` as artifact-specific evidence, then validate the unattended route. The parser suggests `/s` in both slots for silent-capable split media without declaring a separate progress mode. It does not derive unattended switches from branding, a nested MSI, or an older family route.

The documented exit codes are `0` for success, `1` for decompression failure, `2` for cancellation, and `3` for an unexpected fatal error. Do not add the nonzero values as success codes.

<a id="step-5-author-scope-and-apps--features"></a>

## Apps & Features

Check the visible owner before adopting nested MSI or literal uninstall evidence. Cabinet and legacy resource routes can project a sole readable MSI. The compressed resource route also requires a `PBExecMSI` reference to that exact payload path; it does not select one from several MSI candidates. For generic EXE ownership, review the resolved uninstall row, `UNINSTKEY`/`UNINSTALLINFO`, or literal uninstall-key evidence against the [installed-state matching model](../../workflows/installed-state.md#winget-matching-model).

## Scope and architecture

Literal `PBINSTALLSCOPE=0` and `PBINSTALLSCOPE=1` are evidence for user and machine routes respectively. Both values leave selection conditional; verify how each route is selected before duplicating installer entries. Treat the parser's machine fallback from `requireAdministrator` as launch evidence. For nested MSI routes, follow the [wrapper architecture checks](../../workflows/wrapper-installers.md#resolve-the-execution-chain).

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every distinct installer route before submission. For Paquet Builder, compare user and machine launches when `SupportedScopes` contains both values, test the selected package's `/s` behavior, and distinguish cancellation from decompression or nested-installer failure.

## Known examples

- `GDGSoftware.PaquetBuilder`; current media uses the split-archive route and the literal uninstall identity `GDGSoftPB2019`.

### Source references

- [Paquet Builder package command line](https://www.installpackbuilder.com/help/automation-command-line/package-installer-command-line)
- [Archived download.installpackbuilder.com builder installers](https://web.archive.org/web/*/https://download.installpackbuilder.com/pbinst.exe)
- [Archived installpackbuilder.com builder installers](https://web.archive.org/web/*/http://www.installpackbuilder.com/files/pbinst.exe)
- [Archived gdgsoft.com builder installers](https://web.archive.org/web/*/http://www.gdgsoft.com/files/pbinst.exe)
- [Archived gdgsoftware.com x86 builder installers](https://web.archive.org/web/*/https://download.gdgsoftware.com/pb/pbinst.exe)
- [Archived files.gdgsoft.com builder installers](https://web.archive.org/web/*/https://files.gdgsoft.com/pb/pbinst.exe)
- [Archived gdgsoftware.com x64 builder installers](https://web.archive.org/web/*/https://download.gdgsoftware.com/pb/pbinst64.exe)
