# MSIX and AppX workflow

## When to use

Use `InstallerType: msix` for MSIX packages and bundles, or `InstallerType: appx` for AppX packages and bundles. The manifest has no separate bundle installer type. An `.appinstaller` file is a package locator only and is not a WinGet installer.

## Detection

The family probe requires the package or bundle manifest, the other required OPC parts, and a recognized manifest identity. `AppxSignature.p7x` alone is not a match. Package versus bundle comes from the manifest path (never the archive extension). See [MSIX and AppX internals](../../internals/msix-appx/overview.md#detection-invariants).

## Static analysis

### Parse package identity, dependencies, and signature

Select `Installer.MSIX` through [plugin loading](../../../../use-dumplings-functions/references/plugin-loading.md). Use `Get-MSIXInfo` once for full metadata. It can read nested manifests in bundles. Use `-InstallerTypeHint` to preserve the known AppX/MSIX type from the original package URL or previous manifest when the cached file is extensionless. A recognized local extension takes precedence over a hint, and a content-only `msix` fallback is reported as ambiguous.

```powershell
$Info = Get-MSIXInfo -Path $InstallerFile
$Info | Select-Object InstallerType, PackageKind, InstallerTypeAmbiguous, PackageFamilyName, Diagnostics
```

For a vendor feed, use `Get-AppInstallerInfo` on the `.appinstaller` document and analyze the package resolved from its `MainPackage` or `MainBundle`. Keep that package URL as `InstallerUrl`. Do not use the feed version as proof of installed package version.

The registered `msix` partial operation reads outer metadata only. If a known bundle requires one exact architecture, use the [selected stored package reader](../../internals/msix-appx/overview.md#bounds-and-malformed-input) directly. Neither bounded read validates the installer hash or signature trust. Use the complete artifact and `Get-WinGetInstallerAnalysis` with `WinGet.Analysis` selected to check the package signature and blocking diagnostics. `SignatureSha256` hashes the embedded signature part; it is separate from the Windows trust result and `InstallerSha256`. Reject unsigned or untrusted packages for the submission route.

### Record packaged-app identity and display evidence

Use the package family name, package identity version, and publisher metadata. Do not set MSI `ProductCode` or `UpgradeCode`. For bundles, use the outer identity for the package family name and check the declared application packages for architecture and runtime dependencies.

## Manifest shape

```yaml
Installers:
- Platform:
  - Windows.Desktop
  MinimumOSVersion: 10.0.17763.0
  Architecture: x64
  InstallerType: msix
  InstallerUrl: https://example.com/Product-1.2.3-x64.msix
  InstallerSha256: <SHA256>
  SignatureSha256: <APPX_SIGNATURE_SHA256>
  Dependencies:
    PackageDependencies:
    - PackageIdentifier: Microsoft.VCLibs.Desktop.14
      MinimumVersion: 14.0.30704.0
  PackageFamilyName: Publisher.Package_abcdefghijklm
  Capabilities:
  - internetClient
  RestrictedCapabilities:
  - runFullTrust
```

Retain declared capabilities and restricted capabilities. Use the supported target device families and their projected minimum OS version. Review `Dependencies`, `UnknownPackageDependencies`, and diagnostics together using the [packaged-app dependency rules](../../../../author-winget-manifest/references/manifest/dependencies.md#packaged-app-framework-dependencies). Preserve evidenced minimum versions. Do not copy unrecognized framework identities into manifest dependencies or automatically rewrite author-controlled dependencies on update.

## WinGet defaults and overrides

Deployment uses the packaged-app route. Omit EXE command-line switches and normally omit `InstallModes`. See [WinGet defaults](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md).

## Apps & Features

Match the installed registration by `PackageFamilyName` through the [installed-state workflow](../../workflows/installed-state.md#winget-matching-model) (never by a nested MSI or a raw uninstall registry key). Compare installed display metadata separately from the package identity.

## Scope and architecture

`Get-MSIXInfo` leaves `Scope` unset. A direct package's manifest declares its architecture. For a bundle, use the application-package rows for the offered architectures; ignore resource packages or emulation assumptions. The bundle's outer identity need not contain a processor architecture.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for each distinct installer route. Check package registration, available framework dependencies, first-run associations, and upgrade behavior for the selected architecture. Match the installed package family; do not require an MSI-style ARP record.

## Known examples

- `DuckDuckGo.DesktopBrowser`: packaged desktop identity. `OrbForge.Orb`, `Dalux.Dalux`, `TheBrowserCompany.Arc`, and `Python.PythonInstallManager` are examples of package URLs sourced from `.appinstaller` metadata.
- `FilesCommunity.Files`, `TheBrowserCompany.Arc`, and `Microsoft.WindowsApp`: framework dependency evidence.
- `Chill-Astro.LaminaCalculator` 11.28000.16.0 x64 was signed but not trusted on the analysis system. `Microsoft.XmlNotepad` 2.9.0.17 was unsigned; 2.9.0.20 was signed and locally trusted. These are artifact-specific checks.
