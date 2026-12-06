# Standalone WinGet manifest validation

Build a fresh stage in PowerShell 7.4 or later. The machine that runs the stage must already have `powershell-yaml` 0.4.12 on `PSModulePath`. Staging and import do not install modules.

```powershell
$stage = ./Utilities/Testing/New-DumplingsPluginStage.ps1 -Destination (Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid())) -Plugin WinGet.Manifest
& (Join-Path $stage.FullName 'Import-Plugins.ps1') -Plugin WinGet.Manifest
$result = Get-WinGetManifestValidationResult -Path $manifestPath
```

The stage validates local singleton files and multi-file manifest directories with the same vendored schemas as PackageModule. Use `Read-WinGetManifest` to load a supported manifest as a logical model and pass it to `Get-WinGetManifestValidationResult -Manifest` for in-memory validation. `Test-WinGetManifest` is the throwing path API and also supports `-ErrorOnWarning`.

This stage does not provide installed-package matching, installer inspection, manifest authoring and update workflows, or submission. It does not load the runner or call `winget.exe`. Its MSI checks validate manifest fields and switch syntax without opening an MSI.

The stage includes `Installer.Toolkit`, whose shared managed source loader provides the compilation lock used by concurrent imports.
