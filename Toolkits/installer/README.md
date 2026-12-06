# Standalone installer CLI

Use PowerShell 7.4 or later. Some full-inspection backends require Windows. Build a fresh stage from the repository root:

```powershell
$stage = ./Utilities/Testing/New-DumplingsPluginStage.ps1 -Destination C:/temp/dumplings-installers -Plugin Installer.Toolkit, Installer.MSIX, Installer.SevenZipSfx
Copy-Item -LiteralPath ./Toolkits/installer/Invoke-DumplingsInstaller.ps1 -Destination $stage.FullName
pwsh -NoProfile -NonInteractive -File C:/temp/dumplings-installers/Invoke-DumplingsInstaller.ps1
pwsh -NoProfile -NonInteractive -File C:/temp/dumplings-installers/Invoke-DumplingsInstaller.ps1 -Operation Detect -Path C:/fixtures/example.msix
pwsh -NoProfile -NonInteractive -File C:/temp/dumplings-installers/Invoke-DumplingsInstaller.ps1 -Operation Inspect -Family msix -Path C:/fixtures/example.msix
pwsh -NoProfile -NonInteractive -File C:/temp/dumplings-installers/Invoke-DumplingsInstaller.ps1 -Operation Expand -Family seven-zip-sfx -Path C:/fixtures/setup.exe -OptionsJson '{"DestinationPath":"C:/temp/extracted","CollisionAction":"Error"}'
```

The copied script uses its own directory as the stage root. You can instead run it from the checkout with `-StageRoot <path>`. Only use stages you trust: plugin code runs with your privileges. For standalone selection, the CLI reads native family manifests at `Plugins/<id>/<id>.psd1`. Each manifest sits beside its owner's `Plugin.psd1` and must work without injected services.

**Backend selection**
Export the optional family with `-IncludeCore`, then pass a Core row preset. The export includes the host under `Core/` and plugin owners under `Plugins/`. This route requires `powershell-yaml` 0.4.12. Store paths are relative to the preset file, and the selected plugins must be in the supplied stage.

```powershell
$stage = ./Utilities/Testing/New-DumplingsPluginStage.ps1 -Destination C:/temp/dumplings-nsis -Plugin Installer.NSIS.InProcess -IncludeCore
@'
- id: installed
  name: core:plugin-store
  config: { path: . }
- name: Installer.NSIS.InProcess
'@ | Set-Content C:/temp/dumplings-nsis/preset.yaml
pwsh -NoProfile -NonInteractive -File ./Toolkits/installer/Invoke-DumplingsInstaller.ps1 -StageRoot $stage.FullName -PresetPath C:/temp/dumplings-nsis/preset.yaml -Operation Inspect -Family nsis -Path C:/fixtures/setup.exe
```

Without a preset, the CLI lists the available native families that do not require a preset. Use `-Plugin 'Installer.MSI.InProcess,Installer.MSIX'` to start from those owners and include native families in their dependency closure. With `-PresetPath`, Core loads the selected rows and registers the families their runtime instances provide. Do not combine `-PresetPath` with `-Plugin`. In either mode, `-Family` selects a parser from the resulting registry.

For Advanced Installer, select both `Installer.AdvancedInstaller` and `Installer.AdvancedInstaller.InProcess`. Bind the parser row's `advanced-installer-msi` capability to the service row's ID. To select managed MSI inspection as a separate family, add an `Installer.MSI.InProcess` row with `config: { Reader: Managed }`.

**Operations**
`List` reports family IDs, aliases, operations and declared partial-evidence groups. `Detect` probes the named family, or every family in the selected registry if none is named. Other operations require a family and never reroute to another parser. `Expand` requires `DestinationPath`. Its default collision action is `Rename`. The CLI also accepts `Error` but does not allow interactive prompts. It never launches the installer or extracted files.

`InspectPartial` skips the full-file probe and reads only the selected family's supported metadata. MSI uses its portable reader even when full inspection is configured for Native. MSIX reads only outer metadata. A completed partial operation exits `0` while retaining `Applicability: indeterminate` and `WholeFileVerified: false`. Unsupported or incomplete partial evidence exits `2`.

```powershell
$stage = ./Utilities/Testing/New-DumplingsPluginStage.ps1 -Destination (Join-Path ([IO.Path]::GetTempPath()) 'dumplings-partial-msi') -Plugin Installer.Toolkit, Installer.MSI.InProcess
pwsh -NoProfile -NonInteractive -File ./Toolkits/installer/Invoke-DumplingsInstaller.ps1 -StageRoot $stage.FullName -Plugin Installer.MSI.InProcess -Operation InspectPartial -Family msi -Path $InstallerPath -OptionsJson '{"MaximumReadBytes":1048576,"IncludeSummaryInformation":true}'
```

The PowerShell registry command also accepts a borrowed `-Stream`, including a bounded member or HTTP range stream. Set logical and transport budgets separately. The command leaves the stream open at its original position. The CLI accepts local paths and does not acquire remote files.

Standard output contains one JSON object on success or when the registry reports a mismatch, ambiguity, unsupported variant, or incomplete result. Those registry outcomes return exit code `2`; success returns `0`. Bad arguments, missing plugins, and unhandled parser errors return `1` with an error on standard error.
