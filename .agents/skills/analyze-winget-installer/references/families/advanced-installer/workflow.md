# Advanced Installer workflow

Switch documentation: [Advanced Installer EXE setup file](https://www.advancedinstaller.com/user-guide/exe-setup-file.html).

## When to use

Use `InstallerType: exe # Advanced Installer` when WinGet invokes an Advanced Installer bootstrapper EXE. Use the [MSI/WiX workflow](../msi-wix/workflow.md) for direct MSI packages.

## Detection

Use `Get-WinGetInstallerAnalysis` for an unknown file. Markers such as `ADVINSTSFX` are hints only. A recognized footer can still lead to an unreadable catalog or an unsupported transform. Use `Get-AdvancedInstallerFormatInfo` for that distinction and see [probe outcomes](../../internals/advanced-installer/parser-implementation.md#detection-route).

Do not decide the visible Apps & Features type from the presence of an embedded MSI. Advanced Installer EXE packages can expose either MSI ARP entries or EXE-style ARP entries.

## Static analysis

Use [Advanced Installer internals](../../internals/advanced-installer/overview.md) for format support, payload selection, and parser boundaries.

Use [checkout preset loading](../../../../use-dumplings-functions/references/plugin-loading.md#load-a-checkout-preset). Select `Installer.AdvancedInstaller` and `Installer.MSI`, and bind the `installer.msi` capability on `Installer.AdvancedInstaller` to the `Installer.MSI` instance ID. See [module boundaries](../../internals/advanced-installer/parser-implementation.md#module-boundary).

### Parse the bootstrapper and embedded MSI

Inspect the EXE first. Read the selected MSI only for a suitable local payload:

```powershell
$Info = Get-AdvancedInstallerInfo -Path $InstallerFile
$Info.FormatProfileId
$Info.BuilderVersionRange
$Info.MsiPayloadSelection
$Info.PlatformPayloadSelection
$Info.Diagnostics
if ($Info.IsSupported -and $Info.MsiPayloadSelection -and $Info.MsiPayloadSelection.SourceKind -ne 'Download') {
  $MsiInfo = Get-AdvancedInstallerMsiInfo -Installer $Info -Architecture $TargetArchitecture
  $MsiInfo | Select-Object SelectedMsiPath, PackageArchitecture, AppsAndFeaturesInstallerType, AppsAndFeaturesProductCode, InstallLocationSwitch, InstallerBuilderVersion
}
```

Reuse the outer result for payload selection. The full MSI helper reads from a temporary extraction directory and removes it afterward. Its `Path` is not a durable extracted file. Use `Expand-AdvancedInstaller -Path $InstallerFile -Name $SelectedPayloadName -DestinationPath $Scratch -CollisionAction Rename` when you need to keep a member. That helper returns the destination directory. Use `Get-AdvancedInstallerPartialMsiInfo -Path $InstallerFile -Architecture $TargetArchitecture` for a bounded read of a direct embedded MSI. It returns status and, on a supported route, range and nested metadata evidence. It does not extract the payload or verify the whole installer. See [bounded reads](../../workflows/partial-reads.md#keep-integrity-checks-separate) and [media limitations](../../internals/advanced-installer/parser-implementation.md#static-analysis-boundary).

The outer `$Info` object does not project nested MSI ARP fields. Read `ProductCode`, `UpgradeCode`, `AppsAndFeaturesProductCode`, `AppsAndFeaturesInstallerType`, display metadata, and install-location evidence from `$MsiInfo`. An Advanced Installer package can use an MSI product code internally while the MSI Registry table writes a visible custom EXE ARP key such as `Badge Studio 2.5.1`. `Get-AdvancedInstallerMsiInfo` returns that custom key when the table contains literal evidence.

`BuilderVersion` and `InstallerBuilderVersion` are explicit release evidence from different layers. Do not substitute the outer PE product version, MSI product version, or a catalog range. The [controlled 24.x fixtures](../../internals/advanced-installer/parser-implementation.md#behaviorally-distinct-real-fixtures) match Unicode v1 for one embedded-MSI project per tested release. They do not widen the declared range or verify additional build modes.

Pass the concrete target architecture for [WOW64 suffix and fixed-path selection](../../internals/advanced-installer/configuration-and-selection.md#classic-platform-selection). The helper validates the selected MSI architecture separately. It allows an x86 MSI on an x64 or ARM64 target but retains `PackageArchitecture: x86`. It does not treat the x64 MSI selected by an emulated x86 stub as ARM64. A `-Name` match can narrow candidates but does not override a configured path for the supplied architecture.

If `GeneralOptions` defines `MainAppURL`, the runtime takes that download path before the embedded branch. The parser reports `SelectionMethod: MainAppUrl` and does not substitute an unrelated embedded MSI.

If `$Info.PlatformPayloadSelection` is present, the wrapper chooses an MSIX/AppX payload on Windows versions at or above `MinimumWindowsVersion` and the legacy MSI otherwise. Inspect `ModernPayloads`, `PackageFullName`, and `PackageFamilyName`, then analyze both nested packages. Do not let the legacy MSI alone overwrite existing ProductCode or installed-state metadata for this media type.

If the publisher also serves a direct MSI, compare it with the wrapper-selected MSI using [Choose between EXE and MSI](../../../../author-winget-manifest/references/package/artifact-selection.md#choose-between-exe-and-msi). Check whether prerequisites, selection, or visible ARP differ before treating the routes as equivalent.

Read `$Info.PrerequisitePayloads` for physical embedded prerequisite evidence and `$MsiInfo.Prerequisites` for the selected MSI's prerequisite URLs, hashes, command lines, force-install flags, compression, and exact condition-linked searches. `MissingConditionAnalysis` parses the authored MSI expression and defaults unresolved properties to `Unknown`. Pass `-PrerequisiteProperty`, `-KnownPresentPrerequisiteProperty`, or `-KnownAbsentPrerequisiteProperty` only for reviewed target-state scenarios. Analyze each child installer separately before treating its silent command line or elevation behavior as valid.

### Resolve the visible apps & features entry

Advanced Installer can hide the native MSI ARP entry and write a custom uninstall key, for both MSI and EXE packages. Use `AppsAndFeaturesInstallerType` to decide whether `AppsAndFeaturesEntries[0].InstallerType` should be `msi` or `exe`.

If static extraction fails or visibility remains ambiguous, compare [visible and hidden ARP deltas](../../workflows/installed-state.md#arp-collection) in the VM.

### Validate unresolved payload and runtime behavior

Use the [wrapper workflow](../../workflows/wrapper-installers.md#resolve-the-execution-chain) for unresolved routes. For a download selection that remains unclear, inspect the [guest network trace](../../workflows/vm-network-capture.md).

## Manifest shape

Example for a wrapper with verified quiet/passive modes, `APPDIR`, and MSI exit-code forwarding. The return codes are not Advanced Installer defaults. Apply the [return-code rules](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md#installersuccesscodes-and-expectedreturncodes) to the route actually observed.

```yaml
Installers:
- Architecture: x64
  InstallerType: exe # Advanced Installer
  Scope: machine
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  InstallModes:
  - interactive
  - silent
  - silentWithProgress
  InstallerSwitches:
    Silent: /exenoui /quiet /norestart
    SilentWithProgress: /exenoui /passive /norestart
    InstallLocation: APPDIR="<INSTALLPATH>"
    Log: /log "<LOGPATH>"
  ExpectedReturnCodes:
  - InstallerReturnCode: -1
    ReturnResponse: cancelledByUser
  - InstallerReturnCode: 1
    ReturnResponse: invalidParameter
  - InstallerReturnCode: 87
    ReturnResponse: invalidParameter
  - InstallerReturnCode: 1601
    ReturnResponse: contactSupport
  - InstallerReturnCode: 1602
    ReturnResponse: cancelledByUser
  - InstallerReturnCode: 1618
    ReturnResponse: installInProgress
  - InstallerReturnCode: 1623
    ReturnResponse: systemNotSupported
  - InstallerReturnCode: 1625
    ReturnResponse: blockedByPolicy
  - InstallerReturnCode: 1628
    ReturnResponse: invalidParameter
  - InstallerReturnCode: 1633
    ReturnResponse: systemNotSupported
  - InstallerReturnCode: 1638
    ReturnResponse: alreadyInstalled
  - InstallerReturnCode: 1639
    ReturnResponse: invalidParameter
  - InstallerReturnCode: 1640
    ReturnResponse: blockedByPolicy
  - InstallerReturnCode: 1641
    ReturnResponse: rebootInitiated
  - InstallerReturnCode: 1643
    ReturnResponse: blockedByPolicy
  - InstallerReturnCode: 1644
    ReturnResponse: blockedByPolicy
  - InstallerReturnCode: 1649
    ReturnResponse: blockedByPolicy
  - InstallerReturnCode: 1650
    ReturnResponse: invalidParameter
  - InstallerReturnCode: 1654
    ReturnResponse: systemNotSupported
  - InstallerReturnCode: 3010
    ReturnResponse: rebootRequiredToFinish
  ProductCode: <ProductCode>
```

### MSI ARP entry

Use this variant when static extraction and VM evidence show the visible ARP entry is MSI-based:

```yaml
Installers:
- Architecture: x64
  AppsAndFeaturesEntries:
  - UpgradeCode: <UpgradeCode>
    InstallerType: msi
```

Use the embedded MSI `ProductCode`/`UpgradeCode` values for correlation. Add `AppsAndFeaturesEntries[0].InstallerType: msi` only when the package manifest needs to distinguish the visible MSI ARP entry from the outer EXE installer type.

### EXE ARP entry

Use this variant when the embedded MSI ARP entry is hidden with `SystemComponent` or is not the visible primary ARP entry:

```yaml
Installers:
- Architecture: x64
  ProductCode: <CustomARPProductCode>
```

Use the proven custom ARP key. If the visible entry is already EXE-style and matches the other manifest identity fields, do not add an Apps & Features entry just to repeat `InstallerType: exe`.

## WinGet defaults and overrides

WinGet supplies no Advanced Installer defaults for `exe`. Apply the [shared switch rules](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md#installerswitches) to the wrapper's verified forwarding syntax. Preserve `/norestart` or equivalent, and prefer the selected MSI's `InstallLocationSwitch` over a guessed `APPDIR`.

## Apps & Features

Use the [visible entry identified above](#resolve-the-visible-apps--features-entry) and apply the [shared Apps & Features rules](../../../../author-winget-manifest/references/manifest/apps-and-features.md#appsandfeaturesentries).

## Scope and architecture

Use the selected package's scope and architecture evidence; do not rely on the launcher architecture. Where bootstrapper conditions or MSI properties change scope or selection, verify each authored route in the VM.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every distinct manifest route. Check prerequisite behavior, quiet and passive forwarding, visible MSI versus custom EXE ARP, and exit-code propagation. If the wrapper selects both MSI and MSIX by Windows version, validate each applicable route.

## Known examples

- `Cjwdev.ADAccountResetTool`: architecture-selected embedded MSI payloads.
- `FxSound.FxSound`: x86/x64 selection in one bootstrapper and a separate ARM64 payload.
- Evolis Badge Studio: nested MSI metadata exposes a versioned custom EXE ARP key even though the outer `Get-AdvancedInstallerInfo` result has no ARP identity.
