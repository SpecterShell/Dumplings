# InstallBuilder workflow

## When to use

Use this workflow for BitRock, VMware InstallBuilder, and Backstaff InstallBuilder Windows media. The WinGet installer type is `exe`. `InstallBuilder` is the detected family and is not a schema value.

## Detection

`Test-InstallBuilder` requires a valid PE, a readable project, and either a validated Metakit layout or a CookFS index. Branding and switch strings are only routing hints. A `ProjectRecord` result can supply metadata or `project.xml` without passing strict detection or establishing an application payload route.

<a id="binary-structure"></a>
<a id="static-parsing"></a>

## Static analysis

<a id="1-parse-once"></a>

### Parse once

Reuse one `Get-InstallBuilderInfo` result for identity, ARP, switches, scope, and effects. See the [InstallBuilder internals](../../internals/installbuilder/overview.md) for container and project details.

```powershell
$Info = Get-InstallBuilderInfo -Path C:\Path\To\Installer.exe
$Info | Select-Object Family, FormatGeneration, ProductCode, DisplayName, DisplayVersion, Publisher, Scope, RegistryView, DefaultInstallLocation, InstallerSwitches, InstallModes, VisibleArpEntries, HiddenArpEntries, UncertainArpEntries, NestedInstallerCandidates, RuntimeRequirements, Diagnostics
$Info.DynamicProjectLogic | Select-Object EvidenceKind, OwnerType, Property, Phase, SourceCode, ReferencedVariables, VariableValues, AffectedFields
```

<a id="2-interpret-project-and-arp-evidence"></a>

### Interpret project and ARP evidence

Inspect `UnresolvedFields`, `EffectiveRegistryWrites`, and `DynamicProjectLogic` before promoting compiled settings to manifest fields. In particular, inspect phase and condition evidence for post-uninstaller deletes, upgrade-only actions, and association removal. `SourceCode` and `VariableValues` distinguish unresolved project logic from literal defaults; read them without executing Tcl or project expressions. See the [metadata model](../../internals/installbuilder/metadata-model.md#metadata-projection) for rule and action coverage.

Review `RuntimeRequirements` for Java and .NET constraints. A compiled requirement does not identify a WinGet dependency; follow [dependency resolution](../../workflows/installer-analysis.md#5-resolve-external-dependencies). Use the [wrapper workflow](../../workflows/wrapper-installers.md) when `NestedInstallerCandidates` shows an installation-time child (never for a final-page app launch).

<a id="5-inspect-or-extract-payloads"></a>

### Inspect or extract payloads

`PayloadFiles` reflects default selection. Check `PackagedPayloadFiles`, `ConditionalPayloadFiles`, and `ExcludedPayloadFiles` before treating the catalog as installed state. The extractor returns written `FileInfo` objects. With no selector it includes `project.xml` and all supported packaged files, including optional ones. Use a fresh output directory: a CookFS error can leave a partial file, and an error does not roll back earlier writes. See the [extraction contract](../../internals/installbuilder/parser-implementation.md#extraction-api).

Opt into `-AnalyzePrimaryExecutables` when project actions reference the installed executable you need to inspect. Its private scratch tree is separate from the public extraction destination.

```powershell
$Info = Get-InstallBuilderInfo -Path C:\Path\To\Installer.exe -AnalyzePrimaryExecutables -MaximumPayloadAnalysisBytes 536870912
$Info | Select-Object PayloadArchitectures, PayloadAnalysisFiles, PayloadDependencyInfo
```

```powershell
[IO.FileInfo[]]$Files = Expand-InstallBuilderInstaller -Path C:\Path\To\Installer.exe -DestinationPath C:\Output -CollisionAction Rename
[IO.FileInfo[]]$MsiFiles = Expand-InstallBuilderInstaller -Path C:\Path\To\Installer.exe -DestinationPath C:\Output -Name 'payload/setup.msi' -CollisionAction Rename
```

## Manifest shape

Use the artifact-specific fields returned by `Get-WinGetInstallerAnalysis`. The following shape illustrates a project that actually proves all listed modes and switches:

```yaml
Installers:
- Architecture: x64
  InstallerType: exe # InstallBuilder
  Scope: machine
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  InstallModes:
  - interactive
  - silent
  - silentWithProgress
  InstallerSwitches:
    Silent: --mode unattended --unattendedmodeui none
    SilentWithProgress: --mode unattended --unattendedmodeui minimal
    InstallLocation: --prefix "<INSTALLPATH>"
    Log: --debugtrace "<LOGPATH>"
```

Keep `ProductCode`, `AppsAndFeaturesEntries`, `ElevationRequirement`, and registry-view-sensitive fields only when the project provides authoritative evidence.

## WinGet defaults and overrides

<a id="4-review-switches-and-modes"></a>

### Review switches and modes

Generic EXE has no InstallBuilder defaults. Review the compiled mode allowlist and diagnostics before keeping the example switches. For media with separate unattended UI modes, use `none` for silent and `minimal` for progress. On verified legacy Metakit media without that UI selector, use `--mode unattended` in both WinGet silent slots and omit `silentWithProgress` from the mode list. Confirm the location option from the project parameter; do not assume `--prefix`. See [setup runtime](../../internals/installbuilder/setup-runtime.md#parsing-behavior) for the compiled switch evidence.

## Apps & Features

Start with `VisibleArpEntries`. Check whether a post-uninstaller action deletes or hides the built-in row, leaving exactly one deterministic custom visible row. An upgrade may instead reuse the prior registration. See [uninstaller and ARP internals](../../internals/installbuilder/setup-runtime.md#uninstaller-and-arp) for write order, then apply the [WinGet matching model](../../workflows/installed-state.md#winget-matching-model).

## Scope and architecture

<a id="3-determine-scope-elevation-and-architecture"></a>

### Determine scope, elevation, and architecture

Prefer the effective uninstall hive when one is resolved. The parser can fall back to the root-user requirement, PE execution level, or a Program Files destination. These do not prove where a conditional install writes ARP. A project targeting both HKLM and HKCU through `${installer_is_root_install}` does not prove a selectable command-line route. `installationScope` controls shortcut ownership only and does not control installed-product scope.

Check `RegistryView` separately from scope. `windows64bitMode` and a native x64 runtime can affect the view, but neither establishes the architecture of the installed application. Inspect a source-referenced payload executable when that architecture is unresolved. Validate the actual elevation route before retaining `ElevationRequirement`.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every distinct installer route before submission. For InstallBuilder, check the unattended UI selector, the project-defined location parameter, uninstall-command quoting, and upgrade reuse of ARP state. Inspect how component selection, conditional Tcl, and post-uninstaller actions affect the final state. Distinguish installation-time nested execution from a final-page application launch.

## Known examples

- `Phrase.Phrase`
- `Lansweeper.LsAgent`
- `JinweiZhiguang.Lanhu.Photoshop`
- `Hex-Rays.IDA.Free`
- `LiteratureAndLatte.Scrivener`
- `OpenSourcePhysics.Tracker`
- `PawelSalawa.SQLiteStudio`
- `ApacheFriends.Xampp.8`
- `PostgreSQL.PostgreSQL.9`
- `PostgreSQL.PostgreSQL.10`
- `PostgreSQL.PostgreSQL.11`
- `PostgreSQL.PostgreSQL.12`
- `PostgreSQL.PostgreSQL.13`
- `PostgreSQL.PostgreSQL.14`
- `PostgreSQL.PostgreSQL.15`
- `PostgreSQL.PostgreSQL.16`
- `PostgreSQL.PostgreSQL.17`
- `PostgreSQL.PostgreSQL.18`
- `Autodesk.LicensingService`
- `Graphisoft.BIMxDesktopViewer`

### Source references

- [InstallBuilder downloads](https://installbuilder.com/download-step-2)
- [InstallBuilder changelog](https://installbuilder.com/changelog)
- [InstallBuilder user guide](https://releases.installbuilder.com/installbuilder/docs/installbuilder-userguide/)
- [InstallBuilder internals overview](../../internals/installbuilder/overview.md)
- [InstallBuilder coverage](../../internals/installbuilder/coverage.md)
