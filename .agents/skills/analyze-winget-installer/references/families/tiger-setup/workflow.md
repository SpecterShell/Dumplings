# TigerSetup workflow

## When to use

Use `InstallerType: exe` for a confirmed TigerSetup application installer. A generated uninstaller is a different artifact role and is excluded by the detector.

## Detection

`Test-TigerSetupInstaller` validates the PE, footer/layout, metadata hashes, schema, and payload catalog or index. Product strings alone are not sufficient. [TigerSetup internals](../../internals/tiger-setup/overview.md) owns physical generations and their source/fixture coverage.

## Static analysis

Select `Installer.TigerSetup`, then retain one result for the selected scenario:

```powershell
$Info = Get-TigerSetupInfo -Path $InstallerPath
$Info.ARPEntries
$Info.Diagnostics
$Info.DependencyInfo
```

Use `Scope`, `Option`, and `CommandLine` as virtual inputs when evaluating a particular fresh-install route. They do not execute the installer. A dual-scope artifact without a selected scope may have no singular scope/location. Keep raw evidence separate from `Get-WinGetInstallerAnalysis` manifest suggestions.

```powershell
Expand-TigerSetupInstaller -Path $InstallerPath -DestinationPath $ExtractedPath -Name '*.exe' -CollisionAction Rename
Expand-TigerSetupInstaller -Path $InstallerPath -DestinationPath $RawPath -RawEntries -CollisionAction Rename
```

Catalog extraction includes conditional files; it does not simulate their installation. `IncludeUninstaller` reconstructs the state-directory uninstaller and needs an explicit scope for dual-scope media. Actions and dependencies remain declarations only and do not prove that their external effects occurred. See [extraction boundaries](../../internals/tiger-setup/overview.md#bounds-and-malformed-input) for ownership and disk requirements.

## Manifest shape

This example applies to an artifact that supports machine installation. Preserve a different selected scope and do not infer one from the example.

```yaml
InstallerType: exe # TigerSetup
Architecture: x64
Scope: machine
InstallModes:
- interactive
- silent
- silentWithProgress
InstallerSwitches:
  Silent: install --quiet
  SilentWithProgress: install --quiet
  Custom: --scope machine
  Log: --log "<LOGPATH>"
  InstallLocation: --install-root "<INSTALLPATH>"
UpgradeBehavior: install
```

## WinGet defaults and overrides

Generic EXE provides no TigerSetup defaults. Both unattended fields use the same quiet command; that does not establish a separate progress UI. Select supported modes and return mappings from current evidence and [shared defaults guidance](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md). Exit 0 is ordinary success; other results need their actual mapped meaning.

The root override must be absolute. Existing-state no-op and reconciliation paths can retain or reject a different root, so fresh-install projection does not prove upgrade behavior. Review authored path expectations before exposing `InstallLocation`.

## Apps & Features

The built-in key is `registration.key_name`, falling back to `package.id`. User and machine routes use HKCU and HKLM in the native 64-bit view. Inspect all `ARPEntries`, including hidden or custom rows, and select visible evidence through [installed-state interpretation](../../workflows/installed-state.md). The generated uninstaller's state directory is separate from the application's install root.

## Scope and architecture

Use a supported explicit `--scope` route. A user scope needs a writable private application and state directory; a protected custom root can require elevation. Existing installations may preserve scope and options. Do not replace authored scope merely because the parser describes a fresh-install default.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md). Check the selected scope/options, install root, application launch, visible/custom ARP, state-directory uninstaller, logs, and exit codes. Validate action/dependency behavior when it affects the manifest. Do not use runtime fault-injection switches for ordinary validation.

## Known examples

Official TigerSetup media and the controlled rich fixture cover different aspects of the runtime. Historical user/machine and reconstructed-uninstaller observations are recorded in [the fixture evidence](../../internals/tiger-setup/overview.md#representative-fixtures). They do not replace validation of the current application's options, dependencies, or existing-state behavior.
