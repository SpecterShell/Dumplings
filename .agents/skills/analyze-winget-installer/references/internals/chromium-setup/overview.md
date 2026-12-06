# Chromium Setup parser internals

This reference supports parser implementation and review. For installer analysis and manifest authoring, use the [Chromium Setup workflow](../../families/chromium-setup/workflow.md).

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

- [Mini-installer](binary-format.md#mini-installer): embedded setup resources and `InstallConstants` configuration.
- [Chromium Updater](binary-format.md#chromium-updater): packed updater archive, offline bundles, and updater tags.
- [Google Updater](binary-format.md#google-updater): Google-branded current updater behavior.
- [Omaha](binary-format.md#omaha): legacy metainstaller resources, certificate tags, and selected EXE payload.

Each variant must pass the same content-based detection and bounds checks.

## Binary structure

[Variant layouts and offset conventions](binary-format.md#binary-structure).

## Detection invariants

Validate the [resource layouts and variant selection rules](binary-format.md#binary-structure). An isolated marker is only a routing hint. Preserve conditional values as unresolved evidence.

## Metadata projection

Project only structured metadata into the shared parser result. The parser does not construct or detect an ARP `ProductCode`. That field remains unresolved for every supported variant.

## Bounds and malformed input

Apply the shared parser bounds to every offset, size, count, decompressed range, destination path, and recursion boundary. Reject malformed input deterministically.

## Performance considerations

Open the installer once, reuse parsed layout evidence, and prefer bounded streams or selected-entry extraction over whole-file materialization.

The core reader shares one `Open-ChromiumSetupContext` across resource classification and result composition. The registered `ChromiumSetupNative` probe uses structural evidence without forcing a full offline-payload decode. Full information parsing can still export and inspect a nested setup and decode an Omaha stream. Defaults are 16 MiB for certificate data, 2 GiB for resource/decoded offline inspection, and 4 MiB for an offline manifest. The public extractor has a separate 4 GiB output budget.

Selected mini-installer `setup.exe` inspection has a smaller 128 MiB expansion limit. Do not substitute the outer resource limit for that helper's limit when interpreting a failed nested inspection.

## Known gaps

Unsupported variants and conditional runtime behavior remain warnings or unresolved evidence. Arbitrary strings cannot establish them.

## Implementation mapping

- Modules/Dumplings.Plugins/Plugins/Installer.ChromiumSetup/Libraries/Installers/ChromiumSetup.psm1
- Modules/Dumplings.Plugins/Plugins/Installer.ChromiumSetup/Libraries/Installers/ChromiumMiniInstaller.psm1
- Modules/Dumplings.Plugins/Plugins/Installer.ChromiumSetup/Libraries/Installers/ChromiumUpdater.psm1
- Modules/Dumplings.Plugins/Plugins/Installer.ChromiumSetup/Libraries/Installers/ChromiumSetupNative.psm1 for the structural family probe.

## Representative fixtures

Use generated malformed fixtures and the behaviorally distinct real installers cited by the focused tests and family workflow.

## Source references

- [Chromium](https://chromium.googlesource.com/chromium/src)
- [Chromium mini-installer selection](https://chromium.googlesource.com/chromium/src/+/main/chrome/installer/mini_installer/mini_installer.cc)
- [Chromium mini-installer resource constants](https://chromium.googlesource.com/chromium/src/+/main/chrome/installer/mini_installer/mini_installer_constants.cc)
- [Chromium InstallConstants layout](https://chromium.googlesource.com/chromium/src/+/main/chrome/install_static/install_constants.h)
- [Chromium Updater tag format](https://chromium.googlesource.com/chromium/src/+/main/chrome/updater/tag.h)
- [Google Omaha](https://github.com/google/omaha)
- [Omaha certificate tag parsing](https://github.com/google/omaha/blob/main/omaha/base/apply_tag.cc)
- [Omaha metainstaller payload build](https://github.com/google/omaha/blob/main/omaha/installers/build_metainstaller.py)
- [Brave Chromium install modes](https://github.com/brave/brave-core/tree/master/chromium_src/chrome/install_static)
- [Microsoft WebView2 Runtime distribution](https://learn.microsoft.com/en-us/microsoft-edge/webview2/concepts/distribution)
- [Current composition and extraction](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.ChromiumSetup/Libraries/Installers/ChromiumSetup.psm1)
- [Offline selection, decoding, and enterprise-MSI stream callback](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.ChromiumSetup/Libraries/Installers/ChromiumUpdater.psm1)
- [Enterprise stream regressions](../../../../../../Modules/Dumplings.Plugins/Tests/Installers/ChromiumUpdater.Stream.Tests.ps1)
