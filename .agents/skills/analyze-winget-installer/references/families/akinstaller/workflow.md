# AKInstaller and AKInstallerMSI workflow

## When to use

Use this workflow for native AKInstaller setups and AKInstallerMSI wrappers or direct embedded-MSI media. The outer entry remains `InstallerType: exe` even when a nested MSI supplies the visible uninstall identity.

## Detection

`Test-AKInstaller` checks for a bounded native or MSI-bootstrapper archive, or an embedded MSI with AKInstallerMSI Summary Information. The bootstrapper probe recognizes the archive and expected entry names. It does not prove that `Config.ini` selects a parseable primary MSI. Do not infer the family from vendor or product strings. See [detection and format evidence](../../internals/akinstaller/overview.md#detection-invariants).

## Static analysis

Select `Installer.AKInstaller` and retain the inspection result. Use the [AKInstaller internals](../../internals/akinstaller/overview.md) to distinguish classic native, protected-ZIP native, legacy wrapper, and direct MSI evidence.

```powershell
$Info = Get-AKInstallerInfo -Path $InstallerPath
$Info | Select-Object Route, ProductLine, ProductVersion, DisplayVersion, ProductCode, Scope, PackageArchitecture, CanExpand, Diagnostics, UnresolvedFields
```

For native media, `PayloadFiles` describes logical payloads. Review `RegistryWrites`, `FileOperations`, `CompiledProperties`, and `ExtensionModules` when they affect installation. The parser does not run DLL callbacks or settle host-dependent conditions. Consult [current limits](../../internals/akinstaller/overview.md#current-limits) before projecting opaque effects.

For MSI wrappers, review `PrimaryNestedInstallerSelection`, `NestedInstallers`, `LaunchConditions`, and `PrerequisitePayloads`. The parser looks for the configured ProductCode, then a `Start=2` route, then a sole MSI. An ambiguous wrapper without a selector does not justify choosing the first database. Check which product is installed when more than one configured entry could match. Prerequisite `RetvalStopCodes` govern nested continuation only and do not map to WinGet's outer return codes. The direct embedded route exposes `embedded.msi` and its database evidence without inventing a wrapper configuration. Use the [wrapper workflow](../../workflows/wrapper-installers.md) to confirm the chain and its visible owner.

### Extract selected payloads

```powershell
$Expanded = Expand-AKInstaller -Path $InstallerPath -DestinationPath $DestinationPath -Name '*.msi' -CollisionAction Rename
$Expanded.Files | Select-Object FullName, Length
```

`Expand-AKInstaller` returns a single result object (with no file stream). `Files` contains the caller-owned outputs, `ExpandedBytes` counts bytes written, and `EntryCount` counts selected entries, including collision skips. Omit `-Name` for the normal logical payload catalog. `-RawEntries` exports physical archive names under `_akinstaller`. Archive selection preflights entry keys, advertised lengths, and limits. That does not make extraction transactional. Temporary repaired archives and MSI inspection copies are parser-owned. See [bounds and extraction](../../internals/akinstaller/overview.md#bounds-and-extraction-behavior).

## Manifest shape

Use the exact route's switches. This fragment applies only to verified later native setups (classic GZip media and MSI wrappers differ):

```yaml
InstallerType: exe # AKInstaller
InstallModes:
- interactive
- silent
InstallerSwitches:
  Silent: /silent 1 /NoReboot
  SilentWithProgress: /silent 1 /NoReboot
  InstallLocation: /installdir "<INSTALLPATH>"
```

An AKInstallerMSI artifact instead uses the wrapper's forwarding syntax:

```yaml
InstallerType: exe # AKInstallerMSI
InstallModes:
- interactive
- silent
- silentWithProgress
InstallerSwitches:
  Silent: /silent 2 /msiparam "REBOOT=ReallySuppress"
  SilentWithProgress: /msilimitui 67 /msiparam "REBOOT=ReallySuppress"
  Log: /logfile
```

Follow the [manifest installer-field guidance](../../../../author-winget-manifest/references/manifest/installer-fields.md) for placing nested MSI identity in `AppsAndFeaturesEntries`.

## WinGet defaults and overrides

There are no AKInstaller-specific WinGet defaults. Classic GZip media gets only `interactive` and no switches. Later native media uses the same unattended command in both switch slots without declaring a separate progress mode. Add `/eula` only for a proven license gate. For AKInstallerMSI, add an install-location override only when the selected MSI provides a usable `InstallLocationProperty`. `REBOOT=ReallySuppress` completed on sampled wrappers, while forwarding `@norestart` caused MSI error 1639 on a production 5.6 wrapper. Use the exact analyzer's outer return-code evidence and the [return-code guidance](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md) without copying a child's `RetvalStopCodes` or assigning a specialized meaning to generic MSI error 1603.

## Apps & Features

Native packages can have multiple uninstall keys and a compiled `ProductVersion` that differs from ARP `DisplayVersion`. Do not fill a missing ARP publisher from compiled identity. For AKInstallerMSI, match the selected MSI's visible ProductCode, UpgradeCode, and installer type; do not copy `Config.ini` display text. Follow [installed-state collection](../../workflows/installed-state.md#arp-collection) to confirm which keys the route writes.

## Scope and architecture

Test native scope against the compiled uninstall hives and any explicit registry-view overrides. `RegistryViewEvidence: OuterRuntimeDefault` does not prove that an extension writes to that view. For MSI routes, test the selected database's install context; `ALLUSERS=2` can be context-dependent. The outer PE's execution-level request does not establish the scope or effective elevation of the selected installation. Verify architecture against the native application binaries or selected MSI (ignore the stub).

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every behaviorally distinct installer route before submission, even when static analysis resolves the route. For later native setups, test the exact `/silent 1 /NoReboot` route, license gating, extension effects, and reboot handling. Archived 4.5.750 accepted silent arguments but stalled in the tested Windows 11 case. For MSI wrappers, confirm which MSI and prerequisites run in each submitted UI mode and which exit code the wrapper returns. Preserve IncCopy's original filename to avoid its close-running-application guard, and check `.inc` as a first-run association.

## Known examples

- IncCopy 3.0, Update-Download-Tool 1.9.10, and AKPatch Standard 1.1.100: classic native witnesses. Update-Download-Tool reports ARP version `1.7` and key `UDTMaker`.
- AKInstaller 4.4.505, 4.5.750, and 6.6.225: later native layouts.
- `regify.regibox` and `regify.regipay`: MSI wrapper and direct-MSI routes, respectively.
- MPIC Studio's separate `MPIC EntpackerSetup` is a negative branding example.

See the [source references](../../internals/akinstaller/overview.md#source-references) for the documented commands and archived media.
