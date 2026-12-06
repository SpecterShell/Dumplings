# Astrum InstallWizard workflow

## When to use

Use `InstallerType: exe` for recognized Astrum InstallWizard setups. Normal, tiny, and spanned media can expose the same logical project. Use the parser result for the exact artifact; do not pick a route from the application's version string.

## Detection

`Test-AstrumInstallWizard` checks the validated trailer, protected configuration, and complete file catalog of the logical setup. An isolated trailer or a product string is insufficient. Pass `-CompanionFile` for spanned 2.x media. The [detection pipeline](../../internals/astrum-installwizard/parser-implementation.md#detection-pipeline) distinguishes ordinary, signed, tiny, and spanned inputs.

## Static analysis

Select `Installer.AstrumInstallWizard`. Read [Astrum internals](../../internals/astrum-installwizard/overview.md) for trailer and configuration models, and inspect the package once:

```powershell
$Info = Get-AstrumInstallWizardInfo -Path $InstallerPath
$Info | Select-Object ContainerRoute, ConfigurationProfile, ProductCode, Scope, ElevationRequirement, InstallerSwitches, InstallerSuccessCodes, Diagnostics, UnresolvedFields
```

Review `RegistryWrites`, `PayloadCatalog`, `InteractiveOperations`, and `ExecutedPayloads` before projecting system effects. Literal `Nowhere` defaults and the known empty Registry/HKEY_CLASSES_ROOT fallback can resolve custom variables. Other runtime-sourced values and conditional operations remain evidence without guaranteeing ARP or installed files. `Requirements` projects the known Modern2 fields. Earlier profiles retain opaque `Configuration.OptionBlockEvidence` and do not inherit later offsets. `PostInteractiveRecords` preserves partially understood operations. Builder resource payloads are normal catalog entries, while untyped dialog and image ranges are raw evidence. Use the [wrapper workflow](../../workflows/wrapper-installers.md) for configured prerequisite or child executables.

### Extract selected payloads

```powershell
$Files = @(Expand-AstrumInstallWizard -Path $InstallerPath -DestinationPath $DestinationPath -Name '*.exe' -CollisionAction Rename)
```

The command returns caller-owned `FileInfo` output. Omit `-Name` for all installed payload records and a footer-referenced uninstaller with a resolved installed path. The extractor does not use `NoUninstallation` to veto copying those bytes. `-RawEntries` adds descriptor, configuration, companion, and otherwise unplaced evidence under `_astrum`. For spanned media, pass the same explicit, ordered list of companion files with `-CompanionFile` to detection, inspection, and extraction. Reconstruction checks the aggregate length and logical catalog without validating companion order or identity independently. The parser disposes reconstructed or tiny media separately from caller-owned outputs. See [extraction and integrity](../../internals/astrum-installwizard/parser-implementation.md#extraction-and-integrity-model).

## Manifest shape

For a validated 2.x artifact supporting the silent route, this fragment records the process result and exact switches. Supply scope, elevation, and ARP fields only when supported by the evidence below.

```yaml
InstallerType: exe # Astrum InstallWizard
InstallModes:
- interactive
- silent
InstallerSwitches:
  Silent: /silent
  SilentWithProgress: /silent
InstallerSuccessCodes:
- 1
```

Use the [manifest installer-field guidance](../../../../author-winget-manifest/references/manifest/installer-fields.md) for field placement and compaction.

## WinGet defaults and overrides

There are no Astrum-specific WinGet defaults. The 2.x catalog returns success code `1`; the 1.x catalog does not assert one. For 1.x, the parser proposes `/silent` only from the exact runtime-table token. The Early2 profile treats the compiled User Information dialog as a silent blocker. The Modern2 projection keeps silent support based on the controlled 2.29.50 witness, so confirm the selected artifact without generalizing that witness. A license gate can add `/AcceptLicense` under `InstallerSwitches.Custom`. Duplicating `/silent` into `SilentWithProgress` does not establish a separate progress mode.

## Apps & Features

Use the resolved uninstall-key leaf from the compiled registry program, never the application name. Check variable-dependent or conditional records in `RegistryWrites` alongside `ArpEntries`. `NoUninstallation` can leave an ARP key pointing to an uninstaller that was never created. Compare both through [installed-state collection](../../workflows/installed-state.md#arp-collection).

## Scope and architecture

Use the compiled registry hive, destination, and `RequireAdmin` option to select the cases to test. A parser scope fallback from the PE manifest does not settle mixed hives or prove the installed scope. An `asInvoker` setup that needs to write protected machine state can still require an elevated caller. `X64ComplianceMode` selects the registry view only and does not determine the installed binary architecture. Review `PayloadArchitectures` separately.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every behaviorally distinct installer route before submission, even when static analysis resolves the route. Test the selected command and any required license acceptance, then check installed scope, registry view, and uninstaller creation. Controlled Modern2 as-invoker machine media refused unelevated with exit `0` and no partial state. For 1.x, capture the process result without borrowing the 2.x success code.

## Known examples

- BreakAlube PC-GINA 1.0.1.5: compiled variable defaults and a nested driver route.
- Iconico Screen Measurement Pack: outer ZIP with Astrum 1.x and 2.x members.
- Archived builders and controlled normal, tiny, and five-part span samples: [fixture coverage](../../internals/astrum-installwizard/parser-implementation.md#coverage).

The independently implemented parser does not redistribute proprietary builder files. See the [source references](../../internals/astrum-installwizard/overview.md#source-references) for upstream material.
