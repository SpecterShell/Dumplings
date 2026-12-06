# InstallAware workflow

## When to use

Use `InstallerType: exe` for InstallAware setup EXEs.

## Detection

Branding strings are hints. The registered probe requires a validated embedded archive with `mia.lib` or a `.mia` project filename. The broader information reader can recover archive/PE evidence that is insufficient for that strict family confirmation.

## Static analysis

Use [InstallAware internals](../../internals/installaware/overview.md) for the probe, catalog, and metadata boundaries. The current reader does not emulate the InstallAware project script.

### Parse InstallAware metadata and payloads

Select `Installer.InstallAware` through [plugin loading](../../../../use-dumplings-functions/references/plugin-loading.md), then inspect the available evidence:

```powershell
# Select Installer.InstallAware in the plugin preset before running this example.

$Info = Get-InstallAwareInfo -Path $InstallerPath
$Info | Select-Object DisplayName, DisplayVersion, Publisher, Scope, SupportedScopes, RequestedExecutionLevel, WritesAppsAndFeaturesEntry, NestedInstallerFiles, MsiPayloads, Diagnostics
```

### Extract and analyze nested installers

```powershell
$Files = Expand-InstallAwareInstaller -Path $InstallerPath -DestinationPath $DestinationPath -CollisionAction Rename
$Files | Where-Object { [IO.Path]::GetExtension($_) -in '.exe', '.msi', '.msp', '.msix', '.appx' } | ForEach-Object {
  Get-WinGetInstallerAnalysis -Path $_
}
```

The extractor returns path strings. Prefer `-Name` for an exact selected entry; retain required support files when analyzing a child. Follow [wrapper composition](../../workflows/wrapper-installers.md); do not pick an MSI by extension alone.

### Resolve outer or nested ARP ownership

ProductCode and `WritesAppsAndFeaturesEntry` remain null. Current `RegistryWrites` is empty, so empty protocol/extension lists do not prove the application registers none. Use child evidence and VM deltas instead.

### Validate conditional scripts and exit codes

Confirm exact switches and restart behavior per package.

## Manifest shape

Switch documentation: [InstallAware setup command line parameters](https://www.installaware.com/mh52/desktop/setupcommandlineparameters.htm).

The parser does not supply a verified switch profile. Replace these draft placeholders from package-specific evidence and VM validation; do not assume a generic MSI property controls this wrapper.

```yaml
Installers:
- Architecture: x64
  InstallerType: exe # InstallAware
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  InstallerSwitches:
    Silent: '<VALIDATED_SILENT_ARGUMENTS>'
    SilentWithProgress: '<VALIDATED_SILENT_ARGUMENTS>'
```

## WinGet defaults and overrides

Generic EXE has no InstallAware defaults. Add only proven modes and complete outer/child arguments, using [manifest defaults](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md). A catalogued MSI does not prove property forwarding.

## Apps & Features

Determine whether the wrapper, a selected MSI, or another child writes the visible entry. Follow [installed-state interpretation](../../workflows/installed-state.md); PE product strings do not establish that registration.

## Scope and architecture

The parser's machine scope is inferred from `requireAdministrator` and does not prove the child's registration scope. Other execution levels do not establish a user scope. Inspect the selected application architecture and validate the authored scope.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md), checking property forwarding, custom script behavior, restart handling, logs, exit codes, and the actual visible ARP owner.

## Known examples

- `OpenSight.FlashFXP`
- `MaestroSoft.MaestroAarsoppgjoer`
