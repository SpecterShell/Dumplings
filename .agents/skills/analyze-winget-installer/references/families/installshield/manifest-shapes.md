# InstallShield manifest shapes

[Back to the InstallShield workflow](workflow.md)

These are generic EXE entries. Each switch and mode is specific to the launcher and children that were validated. Suppressing the outer launcher UI does not suppress child UI, elevation prompts, or reboots. Apply the [shared switch, mode, and return-code rules](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md).

## Direct installer

Use this shape for an InstallShield EXE that forwards to the selected MSI, when the visible entry belongs to that MSI and both silent modes have been verified. A direct MSI artifact follows the [MSI shapes](../msi-wix/manifest-shapes.md) instead.

```yaml
Installers:
- Architecture: x64
  InstallerType: exe # InstallShield
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  InstallModes:
  - interactive
  - silent
  - silentWithProgress
  InstallerSwitches:
    Silent: /S /V/quiet /V/norestart
    SilentWithProgress: /S /V/passive /V/norestart
    InstallLocation: /V"INSTALLDIR=\"<INSTALLPATH>\""
    Log: /V"/log \"<LOGPATH>\""
  ProductCode: <VisibleMsiProductCode>
  AppsAndFeaturesEntries:
  - UpgradeCode: <MsiUpgradeCode>
    InstallerType: msi
```

The split `/V` arguments are one launcher form. Other wrappers require a compact forwarded string such as `/s /v"/qn /norestart"` or `/s /v"/passive /norestart"`. Use the selected MSI's proven location property. Attach the operand directly to `/v` and escape its embedded quotes as in `/v"INSTALLDIR=\"<INSTALLPATH>\""`, following the [InstallShield command-line reference](https://docs.revenera.com/installshield/helplibrary/IHelpSetup_EXECmdLine.htm). Plain YAML scalars preserve the backslashes shown here.

If only quiet mode is proven, omit `silentWithProgress` from `InstallModes` and use the tested quiet command in the progress switch slot. Use the ARP type of the observed entry, `msi` or `wix` as applicable (never an MSI override for a visible EXE entry). Previously examined wrapper examples include `Zultys.ZAC`, `Sonos.Controller`, `LANCOM.LANconfig`, `Pathloss.AntRad`, and `Thorlabs.ThorlabsDeviceSDK`.

## InstallShield InstallScript package

Use this shape for a confirmed InstallScript-only route that finishes unattended without a caller-supplied response file. A missing extracted MSI alone is not a classification. Do not use Basic MSI `/V` forwarding or infer MSI identity.

```yaml
Installers:
- Architecture: x64
  InstallerType: exe # InstallShield InstallScript
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  InstallModes:
  - interactive
  - silent
  InstallerSwitches:
    Silent: /s
    SilentWithProgress: /s
  ProductCode: <VerifiedInstallScriptUninstallKey>
```

`Celsys.ClipStudioPaint` is a self-contained example: the examined installer embeds a valid `setup.iss` that its default `/s` lookup uses. In contrast, the x86 and x64 `IndexEducation.PronoteClient` samples in [winget-pkgs#112792](https://github.com/microsoft/winget-pkgs/pull/112792) have separate ProductGUIDs and a scrambled `setup.inx` in proprietary cabinet media. Both require an external `setup.iss`. Follow the [silent checks](analysis.md#validate-silent-support-and-nested-behavior) without copying the Celsys switches.

## InstallShield Advanced UI package

Use this shape only when the suite owns the visible entry and the chosen suite and parcel operations complete with the shown arguments.

```yaml
Installers:
- Architecture: x64
  InstallerType: exe # InstallShield Advanced UI
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  InstallModes:
  - interactive
  - silent
  - silentWithProgress
  InstallerSwitches:
    Silent: /silent
    SilentWithProgress: /passive
    InstallLocation: '/INSTALLDIR="<INSTALLPATH>"'
  ProductCode: <VisibleSuiteId>
```

Do not copy a generic MSI exit-code table onto a suite. Follow the [generic EXE return-code rules](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md#installersuccesscodes-and-expectedreturncodes) once the outer results and any forwarded child codes are established. `Trimble.SketchUp.*` and `Trimble.SketchUpViewer` are examples of the suite family; do not assume every release uses the example arguments.
