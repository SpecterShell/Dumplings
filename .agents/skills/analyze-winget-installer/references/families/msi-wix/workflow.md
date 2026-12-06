# MSI and WiX workflow

## When to use

Use `InstallerType: msi` for a direct MSI database whose authoring system is not WiX. Use `InstallerType: wix` when static evidence identifies a WiX-authored MSI. This page also covers Advanced Installer-authored and InstallShield-authored direct MSI packages.

If an EXE wrapper invokes an MSI, follow [wrapper analysis](../../workflows/wrapper-installers.md) for the outer entry and use this page for the selected MSI.

## Detection

Confirm a base MSI with Windows Installer database and product identity evidence. A CFB signature or filename extension alone also fits patches, transforms, and other compound files. See [CFB document classes](../../internals/msi-wix/cfb-database.md#binary-structure). An MSP such as a `Macrobond.Macrobond` patch is not a base MSI, and an MST is not a standalone installer. Neither belongs in the direct MSI shapes below.

## Static analysis

Use [MSI analysis](analysis.md) to inspect the base or transformed database once, classify the builder, and identify the visible ARP and install-location evidence. The [reader workflow](managed-database.md) distinguishes native DTF inspection, portable base inspection, and partial evidence. See [MSI internals](../../internals/msi-wix/overview.md) for implementation details.

### Dependencies

Inspect `LaunchCondition`, `AppSearch`, `RegLocator`, and prerequisite records together; do not match on one Office-related string alone. A blocked install without Visual Studio Tools for Office Runtime can justify `Microsoft.VSTOR`; one blocked without a supported Office application can justify `Microsoft.Office`. Add-in or registry records alone show integration without proving a hard dependency.

If the outer launcher supplies the prerequisite, account for that in the [wrapper route](../../workflows/wrapper-installers.md). A direct MSI may need a [manifest dependency](../../../../author-winget-manifest/references/manifest/dependencies.md) that its wrapper does not.

## Manifest shape

Select the [MSI, WiX, Advanced Installer, InstallShield, or custom-ARP shape](manifest-shapes.md) established by database analysis. Project only fields supported by parser or VM evidence into the installer entry.

If the release also provides an independent NSIS installer, retain both verified installer families. Follow [artifact selection](../../../../author-winget-manifest/references/package/artifact-selection.md#include-independent-installer-families) and keep each route's metadata on its matching entry.

## WinGet defaults and overrides

Follow the shared [WinGet defaults](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md) for `msi` and `wix`. Complete the [install-location property check](analysis.md#determine-install-location-switches-and-modes) even when quiet, passive, and logging defaults work. A custom action that makes `/passive` interactive is a reason to exclude `silentWithProgress` (do not advertise it based on the installer type).

## Apps & Features

Use [visible ARP analysis](analysis.md#identify-the-visible-arp-entry) to distinguish the native MSI entry from a custom or hidden registration. Follow the [manifest ARP rules](../../../../author-winget-manifest/references/manifest/apps-and-features.md#appsandfeaturesentries), including the upgrade-code-only entry when the native MSI identity already matches and an `UpgradeCode` is known.

## Scope and architecture

Use [scope and elevation analysis](scope-and-elevation.md) together with summary-template and payload evidence. Preserve existing manifest intent and use VM validation when either value is conditional or unresolved.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for each distinct installer route, even when static evidence is conclusive. Use the MSI-specific [silent and elevation cases](scope-and-elevation.md#scope-and-elevation) to check launch context and early custom actions.

For an authored install-location override, test a non-default directory containing spaces. Verify that the primary application files land there and inspect the MSI log for the effective property. An ARP `InstallLocation` value alone does not prove that the payload moved.

## Known examples

- `NickeManarin.ScreenToGif`: WiX builder detection.
- `Housatonic.ProjectViewer365` 26.4.1290: InstallShield-authored MSI with `INSTALLDIR`.
- `Figma.Figma`: hidden MSI plus `.msq` ARP identity.
- `CatoNetworks.CatoClient`: silent-install elevation behavior.
