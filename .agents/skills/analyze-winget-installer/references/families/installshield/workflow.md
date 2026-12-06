# InstallShield workflow

## When to use

Use `InstallerType: exe` when WinGet invokes an InstallShield EXE wrapper. Direct InstallShield-authored MSI packages follow the [MSI and WiX workflow](../msi-wix/workflow.md).

InstallShield Advanced UI is a separate EXE family with different switches. Do not apply Basic MSI switches to Advanced UI unless package-specific evidence proves they work.

## Detection
Treat strings such as `InstallShield`, `ISSetup.dll`, and `setup.inx` as routing hints. Confirm [structured container or external media](../../internals/installshield/containers.md#container-family-discrimination) through `Get-InstallShieldInfo`.

Classify the variant before writing manifest fields. The presence of an MSI is not sufficient by itself because Advanced UI and Suite/Advanced UI can carry MSI parcels:

- Basic MSI: the selected MSI is InstallShield-authored but lacks the InstallScript MSI runtime verifier/tables. A Basic MSI may still contain individual compiled InstallScript custom actions in `Binary.ISSetup.dll`. Those actions do not change the project type.
- InstallScript MSI: the selected MSI contains `ISInstallScriptAction`, `ISScriptFile`, `ISInstallScript*`, or `ISVerifyScriptingRuntime` evidence.
- InstallScript-only: the script engine owns installation; see [response-file validation](analysis.md#validate-silent-support-and-nested-behavior).
- Advanced UI or Suite/Advanced UI: a structured `Setup.xml` suite catalog uses an InstallShield bootstrap namespace, including point-release forms such as `2012.2`. Parcel identities are not the suite identity.

## Static analysis
1. Use [Classification](classification.md) to separate Basic MSI, InstallScript MSI, InstallScript, PackageForTheWeb, Advanced UI, and Suite/Advanced UI.
2. Select the corresponding [manifest shape](manifest-shapes.md).
3. Resolve visible ARP ownership and silent behavior through [ARP and silent analysis](analysis.md).
4. Read [InstallShield internals](../../internals/installshield/overview.md) when the setup's project model, runtime lifecycle, media generation, or nested package ownership is unclear.

## Manifest shape

Select the [Basic MSI, InstallScript MSI, InstallScript-only, or Advanced UI shape](manifest-shapes.md) established by classification. Project only fields supported by parser or VM evidence into the installer entry.

## WinGet defaults and overrides

Use the [generic EXE defaults and override rules](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md). InstallShield outer UI suppression does not silence an MSI or prerequisite. Verify forwarding, reboot suppression, and exit codes for the current launcher and children. Do not apply Basic MSI forwarding switches to InstallScript-only or Advanced UI packages.

## Apps & Features

Use [ARP and silent analysis](analysis.md) to identify the visible Apps & Features owner. Do not substitute metadata from a hidden parcel or nested payload unless that payload writes the visible uninstall entry.

## Scope and architecture

Use the [variant classification](classification.md) to distinguish launcher and target architectures and scope. A nested MSI's scope does not set the outer EXE's scope or elevation. Check registration and the launcher-to-child privilege boundary for the exact intended route.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every distinct installer route, even when static classification is conclusive. Use the [variant-specific checks](analysis.md#validate-silent-support-and-nested-behavior) for wrapper forwarding, prerequisite UI, InstallScript response requirements, and elevation.

## Known examples

- `Celsys.ClipStudioPaint`: InstallScript-only exception with usable silent behavior.
- `Trimble.SketchUp`: Advanced UI suite.
- `NorconsultDigital.ISYLinker`: prerequisite and elevation-sensitive InstallShield wrapper.
- `Thorlabs.ThorlabsDeviceSDK`: bundled prerequisites and silent-install elevation behavior.
