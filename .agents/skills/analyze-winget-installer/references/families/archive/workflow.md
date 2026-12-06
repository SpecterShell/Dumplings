# Archive workflow

## When to use

Use this workflow when the downloaded artifact is an archive that contains an installer. Inspect its entries before choosing `NestedInstallerType`; a ZIP is not necessarily portable.

## Detection

Identify the archive by content and a readable catalog. The analyzer has a top-level ZIP route; shared archive helpers can read additional formats without proving WinGet can install those formats. Do not label a RAR or 7z file as a WinGet ZIP merely because a helper opens it.

## Static analysis
Use [archive internals](../../internals/archive/overview.md) for catalog and extraction boundaries, and the [shared file helpers](../../../../use-dumplings-functions/references/files.md) for temporary-file ownership.

1. Run `Get-WinGetInstallerAnalysis -Path C:\Path\To\Product.zip`.
2. Extract only candidate nested installers to a temporary directory.
3. Route each candidate through [Installer analysis](../../workflows/installer-analysis.md) as if it were downloaded directly.
4. Select the file WinGet should invoke and preserve its relative path exactly.
5. Distinguish architecture/locale alternatives from prerequisites and execution chains. A non-portable ZIP entry selects its actual nested installer through `NestedInstallerFiles`. Portable ZIPs may name multiple command targets. Do not list prerequisites as additional installation targets.
6. Apply switches, modes, ARP metadata, scope, and architecture according to the selected nested family.

## Manifest shape

Use this shape after inspecting the nested executable through its focused installer-family workflow:

```yaml
Installers:
- Architecture: x64
  InstallerType: zip
  NestedInstallerType: exe
  NestedInstallerFiles:
  - RelativeFilePath: ProductSetup.exe
  InstallerUrl: https://example.com/Product-1.2.3-x64.zip
  InstallerSha256: <SHA256>
```

Add installer switches only when analysis of the nested EXE proves the complete values.

Use `NestedInstallerType: wix` when `Get-MsiInstallerInfo` identifies WiX. Use the visible MSI or custom ARP product code returned by the parser.

```yaml
Installers:
- Architecture: x64
  InstallerType: zip
  NestedInstallerType: msi
  NestedInstallerFiles:
  - RelativeFilePath: Product.msi
  InstallerUrl: https://example.com/Product-1.2.3-x64.zip
  InstallerSha256: <SHA256>
  ProductCode: '{00000000-0000-0000-0000-000000000000}'
```

## WinGet defaults and overrides

Switch and mode behavior follows the effective `NestedInstallerType`. Remove fields equal to that type's WinGet defaults. A generic nested EXE has no WinGet switch defaults, so provide complete supported values.

When `NestedInstallerType` is `portable`, inspect the complete runtime layout; do not extract only the command EXE. Add `ArchiveBinariesDependOnPath: true` if that executable depends on DLLs, native runtimes, plugins, or required relative-path files that remain in the extracted directory. Omit it for incidental documentation and other unrelated files. Follow the [portable workflow](../portable/workflow.md) for command aliases, PE dependency analysis, and VM verification of the installed command.

## Apps & Features

Use the selected nested family's registration evidence. The ZIP catalog has no independent ProductCode or ARP owner. Follow [installed-state interpretation](../../workflows/installed-state.md) when the child hides its native registration or writes a custom entry.

## Scope and architecture

Use the selected child or portable application (ignore the archive name or the first executable). If one archive contains several architecture variants, select a concrete relative path for each manifest installer entry.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) through the ZIP manifest. Check exact nested selection, preserved runtime companions, child switches/logging, and the registration or portable aliases created by WinGet. Extracting a child manually is not a substitute for testing the archive route.

## Known examples

- `SquadraTechnologies.secRMM`: architecture-specific ZIP archives containing WiX MSI installers.
