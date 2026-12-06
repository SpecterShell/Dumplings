# Qt Installer Framework workflow

## When to use

Use `InstallerType: exe # Qt Installer Framework` when the IFW binary-content cookie/parser identifies the installer. WinGet does not have a dedicated Qt IFW type.

Qt IFW has GUI-only and CLI-capable launcher variants. Only a CLI-capable launcher with its command-line interface enabled supports the silent manifest shape below.

Switch documentation: [Qt Installer Framework CLI](https://doc.qt.io/qtinstallerframework/ifw-cli.html).

## Detection

Require a validated Qt IFW catalog profile with an executable cookie and installer marker for the outer manifest file. A cookie or `installerbase` string alone is insufficient. Maintenance media and separate DAT containers can supply format evidence, but are not standalone installer entries. See [detection invariants](../../internals/qt-installer-framework/overview.md#detection-invariants).

For ordinary authoring, call `Get-QtInstallerFrameworkInfo` once and reuse the result. Use `Get-QtInstallerFrameworkFormatInfo` when diagnosing an unsupported layout, confirming a historical generation, or inspecting a non-installer media role:

```powershell
$Format = Get-QtInstallerFrameworkFormatInfo -Path $InstallerFile
$Format.FrameworkVersion
$Format.FrameworkVersionRange
$Format.MediaRole
$Format.CookieKind
$Format.IsSupported
$Format.IsFallback
$Format.Diagnostics
```

The full metadata result reports the interface separately from format support. Use the PE subsystem, catalog generation, and config together. See [interface evidence](../../internals/qt-installer-framework/overview.md#metadata-projection).

| Result | Meaning |
| --- | --- |
| `InterfaceVariant: CLI`, `CommandLineInterface: Enabled` | The CLI route is available to validate, but unattended installation is not yet proven. |
| `InterfaceVariant: CLI`, `CommandLineInterface: Disabled` | CLI code exists, but `<DisableCommandLineInterface>true</DisableCommandLineInterface>` disables it. |
| `InterfaceVariant: GUI`, `CommandLineInterface: Unavailable` | GUI-only launcher with no WinGet-compatible silent installation. |
| `InterfaceVariant: Unknown` | Partial/ambiguous evidence. Validate manually. |

Do not infer CLI support merely from Qt IFW cookies, `installerbase`, maintenance-tool strings, or the existence of generic command-line options.

## Static analysis

Use [checkout preset loading](../../../../use-dumplings-functions/references/plugin-loading.md#load-a-checkout-preset). Select `Installer.QtInstallerFramework` for both the helpers and the `qt-installer-framework` pipeline contribution. See [implementation mapping](../../internals/qt-installer-framework/overview.md#implementation-mapping).

### Parse metadata and extract required payloads

```powershell
$Info = Get-QtInstallerFrameworkInfo -Path $InstallerFile
$Info.PackageName
$Info.DisplayVersion
$Info.Publisher
$Info.ProductCode
$Info.FrameworkVersion
$Info.FrameworkVersionRange
$Info.FormatGeneration
$Info.FormatProfileId
$Info.PayloadAvailability
$Info.PayloadAvailabilityEvidence
$Info.PackageMetadata
$Info.RepositoryUrls
$Info.Scope
$Info.SupportedScopes
$Info.ScopeEvidence
$Info.RequiresExplicitInstallLocation
$Info.SupportsExistingInstallationOverride
$Info.RecommendedUpgradeBehavior
$Info.UpgradeEvidence
$Info.FileSystemEffects
$Info.RegistryWrites
$Info.ShortcutEffects
$Info.FileExtensions
$Info.Protocols
$Info.AppsAndFeaturesEffects
$Info.Diagnostics

$ExpandedPath = Expand-QtInstallerFramework -Path $InstallerFile -Name '*.exe' -CollisionAction Rename
Get-ChildItem -LiteralPath $ExpandedPath -Recurse -File
```

When scripts are present, read the returned source directly; do not infer behavior from isolated keyword matches:

```powershell
$Info.KnownInstallerValues
$Info.JavaScriptResources | Select-Object Source, Role, VariableAssignments, RawJavaScript
$Info.JavaScriptAnalysisInstructions
```

Read `RawJavaScript` for the actual source. `IsResolved: true` in `VariableAssignments` describes a value at one assignment site only and does not guarantee a branch outcome or final value. See [script evidence and limits](../../internals/qt-installer-framework/overview.md#controller-and-component-scripts).

Follow `JavaScriptAnalysisInstructions`: trace `Controller`, `Component`, prototype callbacks, page callbacks, `beginInstallation`, `createOperations*`, `installer.setValue`, `component.setValue`, package selection, downloadable archives, and operation calls. Evaluate user/machine scope, elevation, architecture, CLI/GUI mode, installer role, and online/offline branches separately. Never execute returned JavaScript on the host. Use the VM when manifest-critical behavior depends on environment, registry, filesystem, network, GUI, user input, dynamic property access, `eval`, or another unresolved call.

Use the same result to classify the command-line interface and install-location behavior:

```powershell
$Info.InterfaceVariant
$Info.CommandLineInterface
$Info.SupportsSilentInstallation
$Info.PESubsystem
$Info.CommandLineInterfaceEvidence
$Info.DefaultInstallLocation
$Info.RequiresExplicitInstallLocation
$Info.InstallLocationEvidence
```

The CLI uses `--root` when supplied and otherwise falls back to config `<TargetDir>`. An empty `TargetDir` fails silent installation, so keep `--root "<INSTALLPATH>"` directly in both silent switches when `RequiresExplicitInstallLocation` is true. MSYS2 is a validated example.

When `RequiresExplicitInstallLocation` is false, omit `--root` from the ordinary silent switches and expose it as the optional `InstallLocation` switch instead.

Use the package metadata and visible ARP evidence for the application identity. `FrameworkVersion` identifies Qt IFW only and never the application's `PackageVersion`.

Use `PayloadAvailability` with `PayloadAvailabilityEvidence`, `PackageMetadata`, and `RepositoryUrls`; do not treat every archive-free binary as an online installer:

| Value | Meaning |
| --- | --- |
| `Embedded` | At least one package archive is indexed in the analyzed binary content. |
| `SidecarData` | The input is a DAT or a same-base DAT candidate exists. Supply the paired file explicitly with `-DataPath` for extraction, even when its base name matches. |
| `OnlinePackages` | Online configuration, package declarations, script markers, or the builder's `offlineOnly=false` indicate an online route. A URL may still be absent, as in the pinned Qt 4.11.0 online fixture. |
| `MissingFiles` | Package archive declarations exist without a resolved embedded, sidecar, or online source, or no package metadata proves that an archive-free medium is intentional. |
| `IntentionallyEmpty` | Package metadata exists and declares no archives or dynamic downloadable archive additions. |

`Expand-QtInstallerFramework` returns the destination directory string. It can extract raw resources and selected package archive members. No written match is an error. Format detection does not establish that a needed archive or unencrypted entry is present. See [payload selection and limits](../../internals/qt-installer-framework/overview.md#payload-selection-and-nested-execution).

Supply local external content explicitly. `-DataPath` accepts paired Qt IFW DAT containers, `-RepositoryPath` accepts local repository roots or `Updates.xml`, and `-PackagePath` accepts package archive files or directories. Repository resolution follows Qt IFW's source-defined `<component>\<version><archive>` convention. These parameters never fetch network URLs:

```powershell
$ExpandedPath = Expand-QtInstallerFramework -Path $InstallerFile -DataPath $PairedDat -Name '*.dll' -CollisionAction Rename
$ExpandedPath = Expand-QtInstallerFramework -Path $InstallerFile -RepositoryPath $LocalRepository -Name '*.exe' -CollisionAction Rename
$ExpandedPath = Expand-QtInstallerFramework -Path $InstallerFile -PackagePath $DownloadedPackageArchives -Name '*' -CollisionAction Rename
```

Use `Operations`, `OperationEffects`, and `Diagnostics` as evidence for [already serialized operations](../../internals/qt-installer-framework/overview.md#performed-operations). A detached format result is not a maintenance operation listing, and the absence of serialized operations does not rule out runtime effects. For associations use `Protocols` and `FileExtensions` backed by explicit registry writes, or follow [installed-state collection](../../workflows/installed-state.md#protocol-and-file-extension-evidence).

### Resolve product UUID and visible ARP identity

Use `ProductCode` only when the package has a stable key under the [generation-specific ARP rules](../../internals/qt-installer-framework/overview.md#metadata-projection). A modern installer with no embedded UUID can generate one at install time. Do not author one observed generated key as stable. Use verified name/publisher matching instead.

### Determine upgrade behavior

Standard IFW installers do not overwrite an existing IFW installation in the same target directory. `PackageManagerCore::installationAllowedToDirectory` rejects the target when `<MaintenanceToolName>.exe` exists. Use `UpgradeBehavior: uninstallPrevious` so WinGet removes the previous installation first. Use `deny` instead only when the package intentionally does not support WinGet upgrades.

The individual `Test-*` and `Read-*FromQtInstallerFramework` functions remain available for callers that need one isolated value. Do not use them after `Get-QtInstallerFrameworkInfo`. Each helper starts a separate parser operation.

### Determine scope and installed architecture

Use the same metadata result for [scope and architecture](#scope-and-architecture). A script can change the configured `AllUsers` value at runtime.

### Compare CLI and GUI examples

CLI-capable and statically validated:

- `MSYS2.MSYS2`
- `reMarkable.reMarkableCompanionApp`

GUI-only and statically validated:

- Qt Linguist 5.12.2: `https://download.qt.io/linguist_releases/qtlinguistinstaller-5.12.2.exe`

Other Qt IFW family examples that must be classified individually:

- `TravisGoodspeed.MaskROMTool`
- `MoganLab.Mogan` (earlier versions)
- `KhronosGroup.VulkanSDK`

### Validate ambiguous interface or script behavior

Do not run `--help` on the host to distinguish variants. Use static interface evidence and the [family VM checks](#vm-validation) for conflicting evidence or runtime-dependent script behavior.

## Manifest shape

Use this for verified CLI silent installation when `RequiresExplicitInstallLocation` is true. Include `silentWithProgress` in `InstallModes` only after observing unattended progress output for that route:

```yaml
Installers:
- Architecture: x64
  InstallerType: exe # Qt Installer Framework
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  InstallModes:
  - interactive
  - silent
  - silentWithProgress
  InstallerSwitches:
    Silent: install --root "<INSTALLPATH>" --accept-licenses --default-answer --confirm-command
    SilentWithProgress: install --root "<INSTALLPATH>" --accept-licenses --default-answer --confirm-command
  UpgradeBehavior: uninstallPrevious
  # ProductCode: <ProductUUID> # Only when static metadata provides a deterministic value
```

Use this when a valid embedded target directory exists:

```yaml
  InstallerSwitches:
    Silent: install --accept-licenses --default-answer --confirm-command
    SilentWithProgress: install --accept-licenses --default-answer --confirm-command
    InstallLocation: --root "<INSTALLPATH>"
  UpgradeBehavior: uninstallPrevious
```

Do not author silent switches for GUI-only or CLI-disabled installers. Find another official installer build or block submission.

## WinGet defaults and overrides

WinGet supplies no Qt IFW defaults for generic `InstallerType: exe`. Follow the [shared switch and mode rules](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md#installmodes). Identical values in both silent slots do not by themselves prove a progress mode. Do not invent a silent override for GUI-only or CLI-disabled builds.

## Apps & Features

Use `AppsAndFeaturesEffects` and `AppsAndFeaturesEntries` to identify maintenance-tool registration separately from performed operations. Apply the [shared Apps & Features rules](../../../../author-winget-manifest/references/manifest/apps-and-features.md#appsandfeaturesentries).

## Scope and architecture

Use `DefaultScope`, `SupportedScopes`, `SupportsCommandLineScopeOverride`, and `ScopeEvidence`. The configured default follows `AllUsers`. For a verified CLI override, keep each `Scope` and its `UserScopeSwitch` or `MachineScopeSwitch` on the corresponding entry. A GUI-only or CLI-disabled launcher does not prove a usable override. Determine architecture from selected installed binaries and launcher compatibility (ignore the ARP registry path).

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every distinct manifest route. Verify CLI mode, root handling, maintenance-tool ARP identity, and upgrade into an existing target. Check whether controller scripts change scope or select another payload. For online media, confirm the required packages are obtained and installed unattended.

## Known examples

- `MSYS2.MSYS2`: CLI-capable installer requiring an explicit target directory.
- `KhronosGroup.VulkanSDK`: generated ProductUUID behavior.
- `reMarkable.reMarkableCompanionApp`: Qt IFW package metadata and scope evidence.

### Source references

See the [Qt Installer Framework internals sources](../../internals/qt-installer-framework/overview.md#source-references).
