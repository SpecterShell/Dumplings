# Plugin authoring

See the [plugin layout specification](../../../../Modules/Dumplings.Plugins/docs/plugin-layout.md) for the canonical directory tree and `Plugin.psd1` property table. Do not duplicate empty folders or no-op entry points (`Initialize.ps1`, `Runtime.ps1`, `Defaults.psd1`, `Config.schema.json`) when a plugin does not need them.

## Choosing `Activation`

`Plugin.psd1` supports three `Activation` modes (default `Eager`):

| Mode | Behavior | When to use |
| --- | --- | --- |
| `Eager` | Imports `Modules` and runs `Runtime.ps1` at startup. | Plugins that must participate immediately in coordinator or worker hooks (`Host.StatusReport`, `Network.Http`, `Messaging.*`, `WinGet.Publication`, `Task.*`). |
| `Lazy` | Skips `Modules` import at worker startup until `$Context.LoadModules()` or `$Runtime.LoadPlugin($Id)` runs. | Zero-cost startup plugins (`Installer.*`, `Source.*`) whose modules are only needed when a task actually selects that source or parser family. |
| `Host` | Bootstrapped directly by `Start-DumplingsHost` before the entrypoint runs. | Core host capabilities (`Host.Environment`, `Host.Preferences`, `Host.Secrets`, `Host.Logging`, `Host.Telemetry`, `Runner.TaskLoop`). |

Remember that `Dependencies` loads code without activating a runtime instance. Any plugin that exposes a runtime service or registers Cordis hooks must be explicitly selected in a preset (e.g., `Presets/core.yaml`).

## `Initialize.ps1` vs `Runtime.ps1`

- **`Initialize.ps1`**: Optional idempotent runspace setup that module imports alone cannot express (such as calling `Register-DumplingsTaskProvider -IfActive`). Never repeat module imports already declared in `Plugin.psd1` `Modules`. Must tolerate repeated invocations in the same runspace.
- **`Runtime.ps1`**: Pure factory taking no parameters, using `$PSScriptRoot` for private paths, and emitting **exactly one** hashtable with no extra pipeline output:

```powershell
@{
  Provides = @('example.service')
  Requires = @{
    http = @{ Capability = 'network.http'; Optional = $true }
  }
  Apply = {
    param($Context, $Config)
    $Context.Provide('example.service', $Service)
    $Context.On('runner:starting', { param($EventContext) ... })
    $Context.Effect({
      param($EffectContext)
      # Setup work
      return { param($UndoContext) <# Idempotent teardown #> }
    })
  }
}
```

Key runtime contracts:

- **Coordinator hook auto-detection**: `TaskLoop.psm1` (`Test-HasCoordinatorLifecycleHook`) statically scans `Runtime.ps1` (and literal `.ps1` filenames referenced in it) for `'providers:register'`, `'runner:starting'`, `'runner:stopping'`, `'task-loop:planned'`, `'worker:before-forced-stop'`, and `'worker:process-exited'` to decide whether to activate the plugin in the coordinator runtime. Always write those hook names as string literals, never computed strings.
- **Paths in config**: Resolve relative paths via `$Context.GetConfigDirectory('/JsonPointer')` (never `$PWD`), so values resolve relative to the preset file that supplied them and defaults resolve relative to the plugin directory.
- **Command-module configuration**: When a runtime instance configures an already imported command module, use `New-DumplingsModuleConfigurationDefinition -ModulePath $ModulePath` so Core sets `$Script:DumplingsPluginConfiguration` for the instance lifetime and restores it on disposal. Only one configured instance per command module can be active in a runspace, and task-scoped runtimes cannot reconfigure shared command modules.
- **Resource ownership**: Register managed disposables via `$Context.Scope.Own($Disposable)` or `$Context.Scope.OwnAsync($AsyncDisposable)`. Publishing a service with `$Context.Provide(...)` does not transfer disposal ownership.

## Common extension points

- **Task provider**: Register in `Initialize.ps1` via `Register-DumplingsTaskProvider -Name <Type> -Create { param([Collections.IDictionary]$Properties) ... } -IfActive`. Return `Name`, `Path`, `Config`, `ScriptPath`, `InvocationSucceeded`, `InvocationSkipped` (and optional `ArtifactOwner` implementing `IDisposable` safe to dispose off-runspace). See [Core task contract](../../../../Core/README.md#task-contract).
- **Source provider**: Register in a `providers:register` hook (runs once in coordinator and once per `ProcessWorker` before `$Registry.Seal()`). Validate task-level source config during `task-loop:planned`.
- **Installer family**: Keep format code in `Plugins/Installer.<Family>` and register with `installer.pipeline` via `$Context.Effect(...)`. Worker `installer.pipeline` registrations must remain ungrouped. Read [parser development workflow](../../analyze-winget-installer/references/parser-development/workflow.md) before modifying installer binary parsers.
- **Coordinator RPC handler** (for `ProcessWorker` compatibility): In `runner:starting`, check `$EventContext.Contains('CoordinatorRpc') -and $null -ne $EventContext.CoordinatorRpc` and register methods via `Register-DumplingsCoordinatorRpcHandler -Broker $EventContext.CoordinatorRpc -Method '<namespace.action>' -Handler { ... }`. In workers, check `Test-DumplingsCoordinatorRpc` and call `Invoke-DumplingsCoordinatorRpc`.

## Configuration defaults, schema, and secrets

- **`Defaults.psd1`**: Sole source of non-secret configuration defaults.
- **`Config.schema.json`**: Validates merged configuration values; do not duplicate default values in the schema.
- **Secrets**: Never store tokens or credentials in `Defaults.psd1`, `Preset.yaml`, or plugin files. Resolve credentials through `Host.Secrets` / `Credentials.Token` or explicit per-repository secret bindings.

## Managed C# sources and assembly caching

When a plugin needs compiled C# (`Source/Managed/*.cs`):

- Load through Core's [AssemblyCache.psm1](../../../../Core/Libraries/AssemblyCache.psm1) (`Import-DumplingsManagedAssembly` / `Test-LoadedManagedTypeSet`) or `Installer.Toolkit`'s managed-source helpers.
- Guard every type load with a type-existence check and synchronization so concurrent worker runspaces and repeated imports never fail attempting to redefine an existing CLR type.
- Compiled assemblies cache outside Git under `$env:DUMPLINGS_ASSEMBLY_CACHE`. Pinned NuGet dependencies live in `NuGetPackages.psd1` and cache under `$env:DUMPLINGS_NUGET_CACHE` with offline local fallbacks.

## Standalone export verification

Whenever you change a plugin's `Dependencies`, `Modules`, `Assets/`, `Source/`, or legal notices, verify that standalone export still works cleanly in a fresh `pwsh` session:

```powershell
$Stage = .\Utilities\Testing\New-DumplingsPluginStage.ps1 -Plugin <PluginId> -Destination .\Sandbox\StageCheck
pwsh -NoProfile -Command ". '$($Stage.FullName)\Import-Plugins.ps1'; Get-Command <ExportedCommand> -Syntax"
Remove-Item -LiteralPath $Stage.FullName -Recurse -Force
```
