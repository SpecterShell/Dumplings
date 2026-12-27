# Load Dumplings plugins

## Choose a loading path

Use PowerShell 7.6 LTS (`pwsh`). Windows PowerShell 5.1 is outside the host contract. A self-contained guest script may document a different minimum.

Core loads Eager command modules before invoking a task. Do not add `Import-Module` statements in `Script.ps1` or `Ice.ps1`; when a task script invokes a command owned by an `Activation = 'Lazy'` plugin (such as `Installer.MSI`, `Task.InstallerCommands`, `Browser.Playwright`, `Installer.Squirrel`, or `Data.ProtocolBuffers`), explicitly declare `Import-DumplingsPlugin '<PluginId>'` in the same branch or scriptblock before calling it (verified by `Utilities/Testing/Test-TaskScriptLazyImports.ps1` and CI). In a fresh shell, load a preset when the operation needs configured services or installer-family registration. A standalone command import supplies commands without activating those services.

## Load a checkout preset

Run from the Dumplings root with the required external modules installed at the versions in [PowerShellModules.psd1](../../../../PowerShellModules.psd1). Load [PowerHTML](external-modules.md) separately if the selected commands use it. Importing `PluginStore.psm1` makes the planner available. It does not import or activate the selected plugins.

```powershell
$Yaml = (Import-PowerShellDataFile -LiteralPath ./PowerShellModules.psd1).Modules | Where-Object Name -CEQ 'powershell-yaml'
Import-Module -Name $Yaml.Name -RequiredVersion $Yaml.Version -ErrorAction Stop
Import-Module ./Core/Libraries/PluginStore.psm1 -ErrorAction Stop
$Plan = Get-DumplingsPluginLoadPlan -Path ./Preset.yaml
$Loaded = . ./Core/Libraries/Import-DumplingsPluginLoadPlan.ps1 -Plan $Plan -AllowLazy $false -PassThru
try {
  Get-Command Get-MsiManagedInstallerInfo -Syntax
} finally {
  if ($Loaded.Runtime) { $Loaded.Runtime.Dispose() }
}
```

Replace the example command with one owned by your selection. Passing `-AllowLazy $false` imports commands from `Activation = 'Lazy'` plugins (such as `Installer.Inno`, `Installer.NSIS`, and `Installer.MSI`) immediately in an interactive shell; with `-AllowLazy $true`, demand-load a lazy owner via `Import-DumplingsPlugin '<PluginId>'` (when bound via `Set-DumplingsActivePluginLoader`) or `$Loaded.Runtime.LoadPlugin('<PluginId>')` (or run `Modules/Dumplings.Plugins/Utilities/Import-CheckoutPlugins.ps1`, which defaults `-AllowLazy` to `$false` and binds `Import-DumplingsPlugin`). Planning checks paths and dependency order without running plugin code. Dot-source the load script to keep initializers in the caller's scope. It activates runtime instances without starting a runner, workers, or task hooks. Dispose the runtime in the creating runspace. Disposal does not unload command modules, so use a fresh session when switching stores or comparing compositions.

To inspect a smaller selection or layer overrides, pass `-PatchPath` (one or more YAML row-sequence overlay files) to `Get-DumplingsPluginLoadPlan` or `Core/Host.ps1`. Run `Core/Host.ps1 -DumpConfig` (or `Format-DumplingsPresetAudit`) to print the composed, secret-redacted configuration without importing plugins. Planning and loading are separate operations, so inspect `$Plan.Entries` before importing an unfamiliar selection.

## Compose the root preset

Core reads `Preset.yaml` in the project root by default. Use one YAML sequence with a `core:plugin-store` row for each trusted local store, followed by `core:include` bundle rows (such as `Presets/core.yaml`, `Presets/parsers.yaml`, and `Presets/gpl-parsers.yaml`) or individual selected owners. A store can contain a `Plugins` directory or the owner directories directly. Registering it makes its descriptors available without executing every plugin.

```yaml
- id: standard
  name: core:plugin-store
  config:
    path: Modules/Dumplings.Plugins
- id: custom
  name: core:plugin-store
  config:
    path: Modules/Custom
- name: Network.GitHub
- id: download
  name: WinGet.Download
  config:
    OperationTimeoutSeconds: 60
```

The second store is illustrative; omit it unless it exists. Owner IDs must be unique across stores. Each `name` selects an exact, case-sensitive plugin ID from `Plugin.psd1`. The optional `id` names the row or instance and defaults to `name`. Store registration accepts only `config.path`, without bindings or a service group.

Later rows with the same ID amend the existing row and cannot change its owner name. Configuration maps merge recursively; arrays, scalars, and explicit nulls replace the previous value. Bindings merge by capability name. `disabled`, `group`, `isolate`, `insert`, and `core:include` follow the unified Cordis row-sequence rules. Compiled C# assemblies and NuGet packages cache on disk under `$env:DUMPLINGS_ASSEMBLY_CACHE` and `$env:DUMPLINGS_NUGET_CACHE` outside Git, and multi-worker runs accept `-WorkerIsolation 'ThreadJob' | 'Process'`. Owner defaults are applied when constructing the runtime configuration.

A descriptor's `Dependencies` loads code and makes declared lifecycle hooks available to Core. It does not activate a configured service instance. Select runtime providers explicitly and use `bind` for capability resolution. Descriptors can set `Activation` to `Eager` (default), `Lazy` (zero-cost at worker startup: declares its exported commands via `Exports` in `Plugin.psd1` and skips `Modules` import until `Import-DumplingsPlugin '<PluginId>'`, `$Context.LoadModules()`, or `$Runtime.LoadPlugin($Id)` runs; used by `Installer.*`, `Source.*`, `Browser.Playwright`, `Task.InstallerCommands`, and other on-demand plugins), or `Host` (used by `Host.Environment`, `Host.Preferences`, `Host.Secrets`, `Host.Logging`, `Host.Telemetry`, and `Runner.TaskLoop`). Command-only owners reject `config`, `bind`, and `group`. Select optional parser backends explicitly; do not rely on their presence in the store.

Root task-provider rows define templates and do not represent running tasks. Task `Config.yaml` can use a provider map or scoped rows that inherit a selected root template. Stores are registered only in the root preset. See [task configuration and dependencies](../../author-dumplings-task/references/task/dependencies-and-providers.md) for that contract.

## Load standalone owner commands

From the Dumplings root, load `PluginStore.psm1` as above and export the desired owner to a new directory outside the source store. Then run the generated import script in a fresh PowerShell session. The export contains the owner and its declared dependencies, including source and licenses.

```powershell
$Stage = Export-DumplingsPluginStore -StorePath ./Modules/Dumplings.Plugins -Plugin Installer.MSI -DestinationPath $StagePath
. (Join-Path $Stage.FullName 'Import-Plugins.ps1')
Get-Command Get-MsiManagedInstallerInfo -Syntax
```

`Import-Plugins.ps1` loads commands and initializers without applying any preset settings or registering installer families. In an export built with `-IncludeCore`, the import script's `-Runtime` switch makes the bundled Core commands available. Use the preset loader to activate instances. For a manual family registry, pass the owner's native family manifest to `Import-InstallerFamilyPlugin` and use its returned descriptor with `New-InstallerFamilyRegistry`. The store's `Plugin.psd1` is an owner descriptor (distinct from a family manifest). See the [standalone installer toolkit](../../../../Toolkits/installer/README.md) for that route.

## Configure a runtime owner

Put options exposed by a configurable runtime owner in its enabled row under `config`. Keep task settings in task `Config.yaml` and runner settings in `Preference.yaml`. Check `Plugin.psd1` for the declared defaults and schema before adding a key. Some command-only owners use operation parameters or packaged data instead. For example, edit the existing downloader row; do not add a second configured instance:

```yaml
- id: WinGet.Download
  name: WinGet.Download
  config:
    OperationTimeoutSeconds: 60
```

## Register Cordis runtime lifecycle hooks

Plugins declare lifecycle handlers in `Runtime.ps1` via `$Context.On('<event>', { param($EventContext) ... })` instead of legacy `Hooks/*.ps1` scripts. Core dispatches `runner:starting` (with `Registry`, `Scope`, and `Storage` for source-provider registration before sealing), `worker:starting`, `task:before`, `task:after`, `task:completed`, `worker:stopping`, `worker:before-forced-stop`, and `runner:stopping`. Cleanup callbacks registered through `$Context.Effect` or stopping hooks must stay idempotent across normal exit, failure, and forced timeout.

Core validates merged settings before activation. Owners using `New-DumplingsModuleConfigurationDefinition` apply them to the already imported command module and restore its prior values on disposal or startup rollback. The command module accepts one active configuration instance per runspace. Standalone calls use packaged defaults, and explicit command parameters override those defaults where the command exposes them.

Relative configuration paths keep the origin of the file that supplied each value. Service implementations use `$Context.GetConfigDirectory('/Path')` with a JSON Pointer to resolve them; descriptor defaults resolve relative to the owner. Do not resolve all plugin configuration paths against the shell's working directory.

Use `bind` to choose a provider instance for a declared capability. It is separate from owner dependencies and task `DependsOn`. If you put a runtime row in a named `group` (or declare a `core:group` row with `insert` and optional `isolate` capability lists), its registry, runtime hooks, `PluginRealm`, `PluginFiber`, and child `ResourceScope` belong to that child realm. Without `isolate`, a child realm inherits non-isolated parent services; isolated capabilities resolve only within the realm. Use `$Loaded.Runtime.GetGroup('your-group')` to access that child. Groups share modules and a runspace, and worker `installer.pipeline` registrations must stay ungrouped. Restart the composition to change it.

For descriptor development and runtime extension, see [Core](../../../../Core/README.md#module-loading) and the [plugin layout](../../../../Modules/Dumplings.Plugins/docs/plugin-layout.md). Do not use a parent PackageModule bootstrap, scan for module-wide indexes, or import a legacy parser submodule.
