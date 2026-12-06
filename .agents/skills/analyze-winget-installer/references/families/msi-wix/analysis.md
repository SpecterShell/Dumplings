# MSI and WiX static analysis

[Back to the MSI and WiX workflow](workflow.md)

## Parse MSI metadata once

Load `Installer.MSI` for direct commands. Use the [reader workflow](managed-database.md#choose-the-reader) to choose native DTF or managed base inspection:

```powershell
# Windows DTF inspection. For a base MSI without DTF, use Get-MsiManagedInstallerInfo instead.
$Info = Get-MsiInstallerInfo -Path $InstallerFile
$Info | Select-Object InstallerBuilder, ProductCode, UpgradeCode, InstallLocationSwitch, Diagnostics
```

Reuse `$Info` without reopening the database with convenience readers. For an authored sidecar that changes database metadata, see [transform and patch inspection](managed-database.md#handle-transforms-and-patches) before choosing which result to use.

## Classify the MSI builder

Route from `$Info.InstallerBuilder`:

- `WiX`: use `InstallerType: wix` and the WiX manifest shape.
- `AdvancedInstaller`: retain `InstallerType: msi`, then use [visible ARP analysis](#identify-the-visible-arp-entry) to select the native-MSI or custom-EXE ARP shape.
- `InstallShield`: retain `InstallerType: msi` and use the InstallShield MSI shape. Do not confuse it with an InstallShield EXE wrapper.
- `Unknown`: use the generic MSI shape unless another structured table or summary marker proves the builder.

Both detailed readers share [builder classification](../../internals/msi-wix/overview.md#builder-detection). It identifies the authoring system only and does not determine the visible ARP behavior or supported install modes.

## Identify the visible ARP entry

Apply the [installed-state criteria](../../workflows/installed-state.md#arp-collection) to distinguish MSI-backed, EXE-style and hidden entries.

Route using the combined `$Info` evidence:

- Native MSI visible: `HidesMsiAppsAndFeaturesEntry` is false and `AppsAndFeaturesProductCode` equals `ProductCode`. Keep `$Info.ProductCode` and follow the [upgrade-code rule](workflow.md#apps--features); do not duplicate other identity fields.
- Custom EXE visible: `HidesMsiAppsAndFeaturesEntry` and `HasCustomAppsAndFeaturesEntry` are true, and `AppsAndFeaturesInstallerType` is `exe`. Use `$Info.AppsAndFeaturesProductCode` and the custom EXE ARP shape.
- `.msq` visible: `HidesMsiAppsAndFeaturesEntry` and `HasMsqAppsAndFeaturesEntry` are true. Use `$Info.AppsAndFeaturesProductCode`, inspect the `.msq` registry rows for `WindowsInstaller`, and use the `.msq` shape when the visible entry is EXE-style.
- Native and custom evidence conflict, or the custom key is conditional: compare ARP entries through the canonical [VM validation workflow](../../workflows/vm-validation.md).

Do not use a hidden native ProductCode as the visible uninstall key. Compare the current MSI with prior manifest evidence because authoring settings can change between versions.

## Determine install location, switches, and modes

Check `$Info.InstallLocationProperty`, `$Info.InstallLocationSwitch`, and `$Info.InstallLocationSource` for every MSI/WiX entry, including direct MSIs from archives. The parser checks candidate public directory properties against the authored directory structure. Confirm that the selected property controls the application payload during VM validation.

Route the result:

- `TARGETDIR="<INSTALLPATH>"`: omit `InstallerSwitches.InstallLocation` because it equals the WinGet default.
- Another verified public property such as `INSTALLDIR`, `INSTALLLOCATION`, `APPLICATIONROOTDIRECTORY`, `INSTALL_ROOT`, or `APPDIR`: write the complete returned `InstallLocationSwitch` override.
- No verified property: check publisher documentation and the MSI directory/component tables before leaving the field unresolved. Omit an unverified switch and record the gap. A null parser result does not establish that custom installation paths are unsupported. Do not invent `INSTALLDIR` from builder convention.
- `WIXUI_INSTALLDIR` present but not connected to installed components: ignore it.

Write the returned non-default switch into `InstallerSwitches.InstallLocation` in the matching draft entry. This applies even when the MSI uses WinGet's default quiet, passive, and log switches. For example, when `$Info.InstallLocationSwitch` returns `INSTALLDIR="<INSTALLPATH>"`, add:

```yaml
InstallerSwitches:
  InstallLocation: 'INSTALLDIR="<INSTALLPATH>"'
```

Preserve the actual returned property name and literal double quotes. During [VM validation](workflow.md#vm-validation), replace `<INSTALLPATH>` with a non-default directory containing spaces and verify the installed application files. Use the [CMD quoting guidance](../../workflows/vm-validation.md#preserve-quotes-in-installer-switches) when PowerShell could consume the quotes.

Compare observed modes against the [WinGet defaults](workflow.md#winget-defaults-and-overrides). If a defensive `SilentWithProgress` override is needed for an MSI that makes `/passive` interactive, use the verified quiet command without advertising the progress mode.

## Record associations and build manifest fields

Reuse `$Info.Protocols`, `$Info.FileExtensions`, and `$Info.RegistryAssociationInfo` as authored MSI evidence. Verify runtime-only associations using [installed-state collection](../../workflows/installed-state.md#protocol-and-file-extension-evidence). Apply the selected [manifest shape](manifest-shapes.md), using recorded installed version where it differs from the MSI's authored version.

## Escalate unresolved behavior to VM validation

Use the [MSI VM checks](workflow.md#vm-validation) and [scope and elevation scenarios](scope-and-elevation.md). In particular, compare MSI and custom ARP visibility and test the actual directory change; do not rely on reading back the supplied property alone.
