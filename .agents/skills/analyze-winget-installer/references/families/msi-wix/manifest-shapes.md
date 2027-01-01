# MSI and WiX manifest shapes

[Back to the MSI and WiX workflow](workflow.md)

Complete [install-location analysis](analysis.md#determine-install-location-switches-and-modes) for every shape. The snippets show the upgrade code when known, following the [manifest ARP rules](../../../../author-winget-manifest/references/manifest/apps-and-features.md#appsandfeaturesentries). Never invent an absent code or treat a custom EXE uninstall key as an upgrade code.

## Direct installer

Use this shape when [builder classification](analysis.md#classify-the-msi-builder) reports a non-WiX or unknown builder and [visible ARP analysis](analysis.md#identify-the-visible-arp-entry) identifies the native MSI entry. Use the detailed result's `ProductCode`.

```yaml
Installers:
- Architecture: x64
  InstallerType: msi
  InstallerUrl: https://example.com/Product-1.2.3-x64.msi
  InstallerSha256: <SHA256>
  ProductCode: <ProductCode>
  AppsAndFeaturesEntries:
  - UpgradeCode: <UpgradeCode>
```

Apply the [WinGet defaults](workflow.md#winget-defaults-and-overrides) and the [MSI scope rules](scope-and-elevation.md#scope-and-elevation).

## WiX MSI package

Use this shape when `$Info.InstallerBuilder` is `WiX` and the native MSI entry is visible. Do not assume that a WiX-authored package uses `INSTALLDIR`.

```yaml
Installers:
- Architecture: x64
  InstallerType: wix
  InstallerUrl: https://example.com/Product-1.2.3-x64.msi
  InstallerSha256: <SHA256>
  ProductCode: <ProductCode>
  AppsAndFeaturesEntries:
  - UpgradeCode: <UpgradeCode>
```

## Advanced Installer MSI package

Use this shape when `$Info.InstallerBuilder` is `AdvancedInstaller` and `$Info.AppsAndFeaturesInstallerType` reports the native MSI entry. Advanced Installer commonly uses `APPDIR`, but retain the shown override only when `$Info.InstallLocationSwitch` returns it. The builder classification does not by itself prove the visible ARP type.

```yaml
Installers:
- Architecture: x64
  InstallerType: msi # Advanced Installer
  InstallerUrl: https://example.com/Product-1.2.3-x64.msi
  InstallerSha256: <SHA256>
  InstallerSwitches:
    InstallLocation: APPDIR="<INSTALLPATH>"
  ProductCode: <ProductCode>
  AppsAndFeaturesEntries:
  - UpgradeCode: <UpgradeCode>
```

Omit the location override if the package uses WinGet's default `TARGETDIR="<INSTALLPATH>"`.

## Advanced Installer MSI with EXE ARP

Use this shape when `$Info.InstallerBuilder` is `AdvancedInstaller`, `$Info.HidesMsiAppsAndFeaturesEntry` is true, and `$Info.AppsAndFeaturesInstallerType` is `exe`. Advanced Installer can hide the native MSI entry through `ARPSYSTEMCOMPONENT=1` or `SystemComponent=1` and author a separate non-GUID uninstall key such as `[ProductName] [ProductVersion]`. Use `$Info.AppsAndFeaturesProductCode` for the visible key (never the hidden MSI `ProductCode`).

```yaml
Installers:
- Architecture: x64
  InstallerType: msi # Advanced Installer
  InstallerUrl: https://example.com/Product-1.2.3-x64.msi
  InstallerSha256: <SHA256>
  InstallerSwitches:
    InstallLocation: APPDIR="<INSTALLPATH>"
  ProductCode: <CustomARPProductCode>
  AppsAndFeaturesEntries:
  - InstallerType: exe
```

The Apps & Features entry exists because the visible ARP type differs from the installer type. Do not include the hidden MSI's `UpgradeCode` under `InstallerType: exe`: WinGet's `ARPHelper.cpp` only looks up MSI `UpgradeCodes` for ARP entries with `WindowsInstaller=1`, whereas manifest `UpgradeCode` values are still indexed unconditionally as strong match fields. Known example: `IPEVO.Vurbo-ai`.

## InstallShield MSI package

Use this shape when `$Info.InstallerBuilder` is `InstallShield` and the MSI can be installed directly. `INSTALLDIR` is not a builder marker. Check `InstallShieldLauncherRequirement` before preferring the direct MSI over the vendor wrapper.

```yaml
Installers:
- Architecture: x64
  InstallerType: msi # InstallShield
  InstallerUrl: https://example.com/Product-1.2.3-x64.msi
  InstallerSha256: <SHA256>
  InstallerSwitches:
    InstallLocation: INSTALLDIR="<INSTALLPATH>"
  ProductCode: <ProductCode>
  AppsAndFeaturesEntries:
  - UpgradeCode: <UpgradeCode>
```

Retain the location override only when verified. `Housatonic.ProjectViewer365` 26.4.1290 is a static-parser example. For the wrapper, use the [InstallShield workflow](../installshield/workflow.md).

## Hidden MSI with `.msq` EXE ARP

Use this shape when `$Info.HasMsqAppsAndFeaturesEntry` and `$Info.HidesMsiAppsAndFeaturesEntry` are both true. Use `$Info.AppsAndFeaturesProductCode`; do not append `.msq` manually. Inspect `$Info.MsqAppsAndFeaturesRegistryRows` and confirm the [visible ARP type](../../workflows/installed-state.md#arp-collection).

```yaml
Installers:
- Architecture: x64
  InstallerType: wix
  InstallerUrl: https://example.com/Product-1.2.3-x64.msi
  InstallerSha256: <SHA256>
  ProductCode: '{MSI-PRODUCT-CODE}.msq'
  AppsAndFeaturesEntries:
  - InstallerType: exe
```

Choose the outer `InstallerType` from the MSI builder, and omit the hidden MSI's `UpgradeCode` because the visible `.msq` or custom EXE uninstall key does not set `WindowsInstaller=1` and WinGet will not scan `UpgradeCode` for it. This shape uses `wix` for the WiX-authored Figma machine installer. Other known `.msq` examples include `Dizzion.Frame`, `MuteMe.MuteMe`, and `Tulip.TulipPlayer`, and custom non-GUID WiX EXE ARP keys such as `observIQ.BindplaneOTelCollector` follow the same shape.

Velopack-generated MSIs use the same custom-entry pattern with a visible `MSI:<PackageId>` key. For example, the Tower MSI hides its GUID-based native entry with `ARPSYSTEMCOMPONENT=1` and explicitly writes `Software\Microsoft\Windows\CurrentVersion\Uninstall\MSI:Tower` without `WindowsInstaller=1`. The MSI artifact therefore has a native `{GUID}` product code, while the visible WinGet-matchable entry is EXE-style with installer-level `ProductCode: MSI:Tower`. Do not strip the prefix or reuse the Velopack EXE key `Tower` for the MSI entry.
