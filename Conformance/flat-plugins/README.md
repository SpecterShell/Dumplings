# Plugin store conformance

Use [New-DumplingsPluginStage.ps1](../../Utilities/Testing/New-DumplingsPluginStage.ps1) to export named plugins and their dependencies to a new directory. The export preserves each owner's tree under `Plugins/<id>`, including its `Plugin.psd1` and legal files. It also includes `Import-Plugins.ps1` and `PluginLayout.psm1`. The owner descriptors are the source of truth for dependencies, command modules, runtime factories, and hooks.

Use `-IncludeCore` if the stage needs the runner or Core's runtime APIs. Import its commands with `Import-Plugins.ps1 -Runtime`, or register the stage as a `core:plugin-store` in a [runner preset](../../Preset.yaml) and pass it to Core with `-PresetPath`. Importing commands alone does not activate runtime instances or lifecycle hooks.

## Sources and tasks

Each source keeps its reader and validator paths in `Assets/Data/Source.psd1`. The same startup hook registers them in a checkout or an export. The GitHub release owner depends on `Network.GitHub` and `Credentials.Token`. Its [credential replay](Source.GitHubRelease.Standalone/README.md) supplies an explicit transport and never contacts GitHub.

Select `Task.Package` for package tasks. It includes `Task.InstallerCommands` so task scripts can use commands such as `Get-MSIXInfo` and `ConvertFrom-SquirrelReleases`. Simple tasks can select that owner separately. Include any other browser, source, or data owners the task uses. The runner's preference gates still control state writes, messaging, and submission. `Messaging.Core` owns status reporting and both queued transport commands. The transport owners supply the direct send commands.

## Command bindings

Create a service definition after importing the installed commands in the same runspace. The definition only binds functions from the selected owner.

```powershell
$stage = ./Utilities/Testing/New-DumplingsPluginStage.ps1 -Destination (Join-Path 'Sandbox' ([guid]::NewGuid())) -Plugin Installer.Toolkit -IncludeCore
& (Join-Path $stage.FullName 'Import-Plugins.ps1') -Runtime
Import-Module (Join-Path $stage.FullName 'PluginLayout.psm1')
$provider = New-DumplingsPluginServiceDefinition -Path $stage.FullName -Plugin Installer.Toolkit
$runtime = Start-DumplingsPluginRuntime -Plugin $provider
try {
  $toolkit = $runtime.Registry.Resolve('Installer.Toolkit', 'Installer.Toolkit')
  & $toolkit['Get-PEArchitectureInfo'] -Path (Join-Path $PSHOME 'pwsh.exe')
} finally { $runtime.Dispose() }
```

A consumer can declare `Requires = @{ 'Installer.Toolkit' = 'Installer.Toolkit' }` and get the same map through `$context.Services['Installer.Toolkit']`.

## Standalone parser

The toolkit CLI inspects local files without executing them. Native families retain their public `Plugins/<id>/<id>.psd1` manifests. Optional GPL families require an explicit preset. For example, the following exports and selects the in-process NSIS parser without importing the facade:

```powershell
$run = Join-Path 'Sandbox/Evidence/flat-plugins' ([guid]::NewGuid())
$stage = ./Utilities/Testing/New-DumplingsPluginStage.ps1 -Destination (Join-Path $run 'store') -Plugin Installer.NSIS.InProcess -IncludeCore
$preset = ./Utilities/Testing/New-DumplingsTestPreset.ps1 -Path (Join-Path $run 'Preset.yaml') -Store @{ installed = $stage.FullName } -Plugin Installer.NSIS.InProcess
./Toolkits/installer/Invoke-DumplingsInstaller.ps1 -StageRoot $stage.FullName -PresetPath $preset -Operation Inspect -Family nsis -Path $InstallerPath
```

`Installer.MSI` supplies the host's MSI commands. Select the separate `Installer.MSI.InProcess` owner for the `msi` family and choose `Reader: Native` or `Reader: Managed` in a runner preset. `Installer.AdvancedInstaller` provides the `advanced-installer-msi` service required by the optional Advanced Installer parser.

## Tests

Run `Invoke-Pester ./Conformance/flat-plugins` from the repository root. The suites build and relocate stores under Pester's test drive. Installer replays use static inspection or extraction of pinned local fixtures. When enabling Pester's XML output, put it under `Sandbox/Evidence/flat-plugins`.
