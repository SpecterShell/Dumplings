# Burn workflow

## When to use

Use `InstallerType: burn` when WinGet invokes a WiX Burn bundle directly. A bundle can register itself and chain packages with independent ARP identities. Use the [wrapper workflow](../../workflows/wrapper-installers.md) to select the route to model.

## Detection

The Burn family probe checks a valid version-2 `.wixburn` CAB layout and a nonempty declared UX range. Confirm registration and chain evidence by reading the manifest. A section name, PE architecture, or filename alone is insufficient. See [Burn internals](../../internals/burn/overview.md#detection-invariants).

## Static analysis

Select `Installer.Burn` through [plugin loading](../../../../use-dumplings-functions/references/plugin-loading.md). This owner is optional in a standalone stage. Its family manifest registers full inspection, extraction, and selected-MSI partial inspection.

### Parse the burn evidence

Start with `Get-BurnInfo` for bundle registration and the default scope. Read the manifest, bootstrapper application data, or package architecture only when the decision needs chain or variable evidence.

```powershell
$Info = Get-BurnInfo -Path $InstallerFile
$ArchitectureInfo = Get-BurnPackageArchitectureInfo -Path $InstallerFile
```

The aggregate result reports authored bundle registration. Its `WritesAppsAndFeaturesEntry` is not proof the entry is visible or that it wins ARP correlation.

### Identify the visible ARP owner

Compare `BurnManifest/Registration` and bootstrapper application data with the non-permanent chain packages. Check which package conditions authorize installation and whether the bundle and each package are visible. If the bundle is hidden and a selected child owns the visible entry, model that child's ARP without changing the outer type. A permanent prerequisite is not the application's identity. Confirm conditional or conflicting registration through [installed-state evidence](../../workflows/installed-state.md#arp-collection).

### Determine architecture

Use `Get-BurnPackageArchitectureInfo` with the chain's conditions and selected payload metadata. An x86 stub can install only x64 packages, as in the examined `Sinew.Enpass` and `Jabra.Direct` bundles. The reported OS compatibility is neither a separate payload architecture nor a reason to author `UnsupportedOSArchitectures`.

### Determine scope

If more detail is needed, `Get-BurnScopeInfo` reports `DefaultScope` from bootstrapper application data or the engine registration fallback. `PackageScopes` is chain evidence only and does not represent the outer scope. The dual-scope heuristic requires paired AllUsers and JustForMe package IDs plus an authored and overridable `InstallAllUsers` variable. Verify both routes and the location-variable names before using the dual-scope shape. Hidden all-users branches alone do not qualify, as seen in `Grammarly.Grammarly.Office`.

### Determine switches and install modes

Review the bootstrapper's overridable variables and keep the verified scope selector and location switch with the matching entry. The bundle interprets the outer switches, so a child MSI's quiet, location, or reboot options do not establish the outer syntax. Apply [WinGet defaults](#winget-defaults-and-overrides) after validating the exact route.

### Analyze chained payload metadata and associations

Use `Expand-BurnInstaller` with a reviewed selector and a noninteractive collision action. Resolve the extracted file against the manifest; do not rely on a collision-renamed filename. External and detached payloads are not fetched. Analyze the selected MSI with the [MSI reader workflow](../msi-wix/managed-database.md), or use the child EXE's parser. Check runtime-only associations through [installed state](../../workflows/installed-state.md#protocol-and-file-extension-evidence).

```powershell
$Payloads = Expand-BurnInstaller -Path $InstallerFile -DestinationPath $ExtractedPath -Name $ReviewedSelector -CollisionAction Rename
```

For base MSI fields only, the `burn` registry declares `InspectPartial` with field `Msi`. Supply the exact `ContainerId`, root `PayloadId`, `ReadMsi` callback and an explicit spool budget. This [managed CAB route](../../internals/burn/overview.md#bounds-and-malformed-input) has no Windows fallback for LZX, Quantum, or linked sets. Full path-based extraction can use the Windows CAB backend for unsupported managed compression. Follow the [bounded-read rules](../../workflows/partial-reads.md); nested MSI evidence does not establish outer ARP.

### Build the manifest

Keep the visible bundle or payload key at installer level. Choose the shape below and apply the shared [Apps & Features rules](../../../../author-winget-manifest/references/manifest/apps-and-features.md#appsandfeaturesentries).

### Escalate unresolved behavior to VM validation

Carry any unresolved scope selection, ARP visibility, or child forwarding questions into the mandatory [Burn VM checks](#vm-validation).

## Manifest shape

Use this shape when the visible entry belongs to the bundle. Add `Scope` only for the verified route. Do not add an Apps & Features entry solely to store a bundle `UpgradeCode` when no visible mismatch requires the entry.

```yaml
Installers:
- Architecture: x64
  InstallerType: burn
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  ProductCode: <VisibleBundleProductCode>
```

### Dual scope

This example is specific to Python-style Burn bundles with proven `InstallAllUsers` and separate location variables. Verify the exact variables on the current bundle before copying them to another bootstrapper.

```yaml
Installers:
- Architecture: x64
  InstallerType: burn
  Scope: user
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  InstallerSwitches:
    InstallLocation: 'DefaultJustForMeTargetDir="<INSTALLPATH>"'
    Custom: InstallAllUsers=0
  ProductCode: <ProductCode>
- Architecture: x64
  InstallerType: burn
  Scope: machine
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  InstallerSwitches:
    InstallLocation: 'DefaultAllUsersTargetDir="<INSTALLPATH>"'
    Custom: InstallAllUsers=1
  ProductCode: <ProductCode>
```

### Chained MSI/WiX owns visible ARP

Use this shape when a chained WiX MSI owns the entry and the bundle's entry is absent or hidden. Use `msi` for another MSI builder (use `wix` only for WiX). Do not use the nested package code when the bundle still owns the matched entry.

```yaml
Installers:
- Architecture: x64
  InstallerType: burn
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  ProductCode: <VisibleMsiProductCode>
  AppsAndFeaturesEntries:
  - UpgradeCode: <MsiUpgradeCode>
    InstallerType: wix
```

## WinGet defaults and overrides

Use the [shared Burn defaults and override rules](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md). Keep scope-dependent `Custom` and `InstallLocation` overrides on their respective entries.

## Apps & Features

Resolve [bundle versus child ownership](#identify-the-visible-arp-owner) before writing overrides. Keep an evidenced `UpgradeCode` with a required Burn Apps & Features item.

## Scope and architecture

Use [scope evidence](#determine-scope) and the [selected payload's architecture](#determine-architecture). Unresolved values are not grounds to fill `Scope` from the stub or an unrelated chained package.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for each distinct installer route. For Burn, check each requested scope, bundle versus payload visibility, quiet/passive completion, no-reboot behavior, and the relationship between child exit codes and the outer result.

## Known examples

- `Python.Python.3.13` and `Python.Python.3.14`: dual-scope Burn layouts.
- `Crestron.AirMedia`, `DATEV.Belegtransfer`, `Grammarly.Grammarly.Office`, `IkiruPeople.VoyagerInfinitySaaSClient`, `PlanGrid.PlanGrid`, `Proton.ProtonDrive`, `RabbitCompany.Passky`, and `Slido.Slido`: user-scope evidence in previously examined bundles.
- `Sinew.Enpass` and `Jabra.Direct`: x86 stubs with x64-only payload evidence.
