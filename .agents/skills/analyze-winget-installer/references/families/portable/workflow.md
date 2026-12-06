# Portable workflow

## When to use

Use this workflow for a loose portable command binary or an archive whose selected binaries run without installation. Reject portable classification when the artifact installs services, drivers, ARP entries, or launches a setup or bootstrap process.

## Detection

Identify PE files by content and inspect their headers, imports, CLR metadata, runtime sidecars, and adjacent native DLLs. A DLL can provide static evidence but is not automatically a portable command target. A valid PE or application icon does not establish portable behavior; check for an unidentified custom installer through the [generic EXE workflow](../generic-exe/workflow.md).

## Static analysis
Use `Get-PEArchitectureInfo` and `Get-PEDependencyInfo` with the executable's shipped sidecars, as shown under [Scope and architecture](#scope-and-architecture). See [Portable internals](../../internals/portable/overview.md) for PE, .NET host, and Tauri asset structures.

## Manifest shape

```yaml
Commands:
- product
Installers:
- Architecture: x64
  InstallerType: zip
  NestedInstallerType: portable
  ArchiveBinariesDependOnPath: true
  NestedInstallerFiles:
  - RelativeFilePath: Product.exe
    PortableCommandAlias: product
  InstallerUrl: https://example.com/Product-1.2.3-x64.zip
  InstallerSha256: <SHA256>
```

List the intended command targets in `NestedInstallerFiles`. Set `ArchiveBinariesDependOnPath: true` only when they need adjacent files at runtime (do not set it merely because the archive includes documentation or icons). Follow [archive path dependencies](../../../../author-winget-manifest/references/manifest/installer-fields.md#archive-binaries-that-depend-on-the-installation-path) and [command aliases](../../../../author-winget-manifest/references/manifest/installer-fields.md#commands-and-portable-command-aliases) for helper-file handling and field placement.

```yaml
Installers:
- Architecture: x64
  InstallerType: portable
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  Commands:
  - product
```

A direct portable installer must have exactly one `Commands` value under this project's authoring convention. It defines the command alias, while the physical filename/alias behavior depends on the client version, as described in [Commands and portable command aliases](../../../../author-winget-manifest/references/manifest/installer-fields.md#commands-and-portable-command-aliases). When the downloaded filename includes architecture, platform, toolchain, version, or packaging text, derive the clean command from the project's documentation. For example, use `codex` for `codex-x86_64-pc-windows-msvc.exe`.

## WinGet defaults and overrides

Omit `InstallModes` and `InstallerSwitches`; no installer wizard is invoked. Complete mandatory [VM validation](../../workflows/vm-validation.md), with additional attention when first run mutates the machine, architecture depends on native DLL loading, or portable behavior remains ambiguous.

## Apps & Features

WinGet creates its own portable-package registration. Do not invent an application ProductCode from PE metadata, the download filename, or a bundled uninstaller. An application that performs its own installation needs the corresponding installer workflow.

## Scope and architecture

```powershell
$Related = Get-ChildItem C:\Path\To -File | Where-Object { $_.Name -match '\.(dll|runtimeconfig\.json|deps\.json)$' }
$Architecture = Get-PEArchitectureInfo -Path C:\Path\To\Product.exe -RelatedFile $Related.FullName
$Dependencies = Get-PEDependencyInfo -Path C:\Path\To\Product.exe -RelatedFile $Related.FullName
```

Use `RecommendedWinGetArchitecture` when singular and create concrete entries from `RecommendedWinGetArchitectures` when multiple values are supported. AnyCPU still requires concrete architectures. Never use `neutral` when a package contains PE binaries. Native ARM32 PE machine values map to WinGet `arm`. When the archive includes DLLs, pass them through `-RelatedFile` and use their architecture and import evidence both to constrain the executable architecture and to decide whether `ArchiveBinariesDependOnPath` is required.

`Get-PEDependencyInfo` reports runtime requirements and whether related files satisfy them. Distinguish a framework-dependent .NET application from a self-contained deployment before adding dependencies. Use the [dependency workflow](../../../../author-winget-manifest/references/manifest/dependencies.md) for package mappings and requirements that this PE helper cannot infer.

## Tauri assets

Use the Tauri helpers on the application executable (never on its installer wrapper):

```powershell
$Tauri = Get-TauriExecutableInfo -Path C:\Path\To\Application.exe
if ($Tauri.CanExpand) {
  Expand-TauriExecutable -Path C:\Path\To\Application.exe -Name '/index.html' -CollisionAction Rename
}
```

Call `Get-TauriExecutableInfo` once and reuse its result. `CanExpand: false` can mean a custom or URL-backed asset provider, so it does not prove that the application has no frontend assets. `BundleType` describes the application's build target and does not reclassify it as an outer NSIS or MSI installer. Keep reverse-domain strings and unresolved resource candidates out of manifest identity. ABI generations and extraction limits belong in [Portable internals](../../internals/portable/overview.md).

## VM validation

Follow the [VM validation workflow](../../workflows/vm-validation.md). Install through WinGet, open a fresh shell, and verify every authored `Commands` or `PortableCommandAlias` value resolves to the intended binary. Confirm helper binaries without aliases are not presented as commands.

## Known examples

- `1357310795.TboxWebdav`: framework-dependent and self-contained .NET variants.
- `Logtalk.Logtalk`: source-only package where `Architecture: neutral` is valid because no binary is present.
