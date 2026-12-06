# NSIS workflow

## When to use

Use `InstallerType: nullsoft` when WinGet invokes an NSIS/Nullsoft installer directly. If the NSIS installer only wraps another installer, keep `InstallerType: nullsoft` for the invoked EXE but model Apps & Features metadata from the payload that writes the visible ARP entry.

## Detection

Start with `Get-WinGetInstallerAnalysis` for an unknown EXE. An aligned `DEADBEEF` / `NullsoftInst` signature is a routing hint only and does not prove a complete NSIS layout. A strict `Get-NSISInfo` call can throw on a mismatch or a malformed or unsupported layout.

Use `Get-NSISFormatInfo -Path $InstallerFile` when only format evidence is needed. The selected ABI range is not an exact compiler version. NSISBI recognition does not prove the external payload is present or every compiled effect is supported. See [supported formats](../../internals/nsis/overview.md#supported-formats-and-variants) and [detection routes](../../internals/nsis/parser-implementation.md#route-selection).

## Static analysis

1. Parse once with `Get-NSISInfo` and determine visible ARP ownership through [NSIS analysis](analysis.md). Reuse `ParserVersionInfo`. Do not call `Get-NSISFormatInfo` for the same file unless only format evidence was requested.
2. Select the matching [manifest shape](manifest-shapes.md).
3. If `$Info.IsElectronBuilder` is true, inspect [electron-builder feeds](electron-builder.md). Use the dedicated helper only when additional evidence is needed.
4. Resolve architecture, scope, and silent behavior through [Scope and silent behavior](scope-and-silent.md).

Follow the [preset selection and extraction examples](analysis.md#parse-nsis-metadata-once) before invoking family helpers. When the format reports `HasExternalFile`, do not author the EXE alone if installation requires its sidecars. See [selected payload extraction](analysis.md#identify-the-visible-arp-owner) for supplying local media.

## Manifest shape

Select the [direct, localized-ARP, dual-scope, or nested-payload shape](manifest-shapes.md) established by static analysis. Project only fields supported by parser or VM evidence into the installer entry.

If the release also provides an independent WiX MSI, retain both verified installer families. Follow [artifact selection](../../../../author-winget-manifest/references/package/artifact-selection.md#include-independent-installer-families); do not apply the equivalent EXE/MSI-wrapper exception to NSIS.

## WinGet defaults and overrides

Use the [canonical switch and mode defaults](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md#installerswitches). WinGet uses `/S` for both silent slots and has no Nullsoft log default. The `silentWithProgress` slot therefore does not prove a distinct progress UI. Keep verified non-default switches and do not copy the generated trailing `/D=<INSTALLPATH>` into the manifest.

`Ekahau.Capture` is a custom quoting exception: its literal argument is `"/DIR=<INSTALLPATH>"`, authored as `InstallLocation: '"/DIR=<INSTALLPATH>"'`. Verify whole-switch quoting before applying it to another installer.

## Apps & Features

Use [visible ARP analysis](analysis.md#identify-the-visible-arp-owner) to distinguish outer registry writes from nested payload registration. Do not substitute metadata from a hidden or nested payload unless that payload writes the visible uninstall entry.

## Scope and architecture

Use [scope and architecture analysis](scope-and-silent.md), including targeted scope parses for MultiUser installers. Preserve existing manifest intent and use VM validation when either value is conditional or unresolved.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every distinct manifest route. Use the focused checks in the linked analysis pages. Apply the [bounded retry procedure](electron-builder.md#vm-validation-retries-for-the-known-nsis-crash) only when an electron-builder failure matches the documented crash.

## Known examples

- `CCF.CCFLink`: explicit uninstall registry metadata in compiled NSIS code.
- `CometNetwork.BitComet`: architecture-dependent ARP identities.
- `KDE.Rolisteam`: dual-scope NSIS behavior.
- `HaiYing.AionUi`: nested or custom ARP ownership requiring warning preservation.
