# Architecture and boundaries

## Repository topology

Dumplings spans three independently versioned Git repositories:

| Repository | Path | License | Owns |
| --- | --- | --- | --- |
| `SpecterShell/Dumplings` | `.` (root) | MIT | `Preset.yaml`, `Presets/*.yaml`, `Preference.yaml`, `PowerShellModules.psd1`, `Tasks/`, `Utilities/Testing/`, `Conformance/`, `.agents/skills/`, `AGENTS.md` |
| `SpecterShell/Dumplings.Core` | `Core/` | Apache-2.0 | Cordis host (`Host.ps1`, `Index.ps1`, `Libraries/Host.psm1`), plugin store/preset/runtime engine, `Worker.ps1`, `ProcessWorker.ps1`, `CoordinatorRpc.psm1`, `TaskDependency.psm1`, `Synchronization.psm1`, `AssemblyCache.psm1`, managed kernel (`Assets/*.cs`) |
| `SpecterShell/Dumplings.Plugins` | `Modules/Dumplings.Plugins/` | Apache-2.0 (+ opt-in GPL parsers) | All selectable plugins under `Plugins/<PluginId>/`, store-level `Tests/`, `Utilities/`, `docs/plugin-layout.md`, `THIRD-PARTY-NOTICES.md`, `Licenses/` |

Review and commit diffs inside `Core/` and `Modules/Dumplings.Plugins/` separately before bumping submodule pointers in the root repository.

## Code placement rules

Decide where code belongs before writing files:

- **`Core/Libraries/` and `Core/Assets/`**: Task-agnostic orchestration, plugin loading, Cordis service/hook kernel, worker scheduling, cross-process RPC transport, synchronization, assembly caching, and argument completion. Core must remain independent of WinGet, Telegram, Matrix, and specific installer families.
- **`Modules/Dumplings.Plugins/Plugins/<PluginId>/`**: Selectable capabilities with explicit ownership:
  - `Host.*` / `Runner.TaskLoop`: Host boot capabilities (`Host.Environment`, `Host.Preferences`, `Host.Secrets`, `Host.Logging`, `Host.Telemetry`, `Host.StatusReport`, `Runner.TaskLoop`).
  - `Network.*`: Shared HTTP resilience (`Network.Http`), GitHub API (`Network.GitHub`), web helpers (`Network.Web`), installer tracking (`Network.InstallerTracking`), source identity (`Network.SourceIdentity`).
  - `Task.*`: Task base/models (`Task.Base`, `Task.Package`, `Task.Simple`) and task commands (`Task.Commands`, `Task.InstallerCommands`).
  - `Source.*`: Reusable upstream release/feed providers. Introduce a shared provider when at least three tasks share the same upstream source contract.
  - `Installer.Toolkit` vs `Installer.<Family>`: Shared binary/archive/PE/pipeline mechanics belong in `Installer.Toolkit`; family-specific parsing and notices belong in `Installer.<Family>`.
  - `WinGet.*`: Manifest schema/validation (`WinGet.Manifest`), editing (`WinGet.Authoring`), state projection (`WinGet.Update`), analysis (`WinGet.Analysis`, `WinGet.Analysis.Partial`), download (`WinGet.Download`), repositories (`WinGet.Repository*`), publication (`WinGet.Publication`).
- **Never create an unowned `Shared/` directory**. Every reusable module must belong to a named plugin with a `Plugin.psd1` descriptor.
- **Leave `Tasks/` untouched** unless the user explicitly asks to migrate or modify tasks.

## Preset composition

The root [Preset.yaml](../../../../Preset.yaml) registers trusted local stores (`core:plugin-store`) and composes bundle files via `core:include`:

- [Presets/core.yaml](../../../../Presets/core.yaml): Core runtime, host, messaging, network, source, task, and WinGet plugins.
- [Presets/parsers.yaml](../../../../Presets/parsers.yaml): Permissively licensed installer parsers (`Installer.Toolkit`, `Installer.MSI`, `Installer.Burn`, `Installer.PE`, etc.).
- [Presets/gpl-parsers.yaml](../../../../Presets/gpl-parsers.yaml): Opt-in GPL installer parsers (`Installer.AdvancedInstaller`, `Installer.Inno`, `Installer.NSIS`, `Installer.QtInstallerFramework`, `Installer.SetupFactory`).
- [Presets/winget-repository.yaml](../../../../Presets/winget-repository.yaml) and [Presets/winget-publication.yaml](../../../../Presets/winget-publication.yaml): Repository read chains (`WinGet.Repository.Local` first, then `SpecterShell/winget-pkgs`) and publication bindings.

Adding a plugin directory under `Modules/Dumplings.Plugins/Plugins/` does not activate it. Register new plugins in the appropriate `Presets/*.yaml` bundle (or task-scoped preset) and inspect the composed configuration with `.\Core\Host.ps1 -DumpConfig` before running.

## Mechanically enforced governance guards

[Test-RepositoryGovernance.Tests.ps1](../../../../Utilities/Testing/Test-RepositoryGovernance.Tests.ps1) fails CI and local checks on any violation of these invariants:

1. **No new module-wide `$ErrorActionPreference`**: Never assign `$ErrorActionPreference` at the top level of a `.psm1` in `Core/Libraries/` or `Modules/Dumplings.Plugins/Plugins/`. Pass `-ErrorAction Stop` explicitly on calls or scope `$ErrorActionPreference` inside individual functions.
2. **No cross-plugin relative imports**: Never use `Import-Module ../...` or `using module ../...` inside `Modules/Dumplings.Plugins/Plugins/`. Declare dependencies in `Plugin.psd1`.
3. **Acyclic plugin dependencies**: `Dependencies` across all `Plugin.psd1` files must form a DAG.
4. **No undeclared static cross-plugin function calls**: Every static command call in a plugin targeting a function owned by another plugin must be satisfied by the caller's own plugin or its transitive `Dependencies`.
5. **GPL opt-in isolation**: GPL parser owners must appear only in `Presets/gpl-parsers.yaml` (never in `Presets/core.yaml` or `Presets/parsers.yaml`), and [THIRD-PARTY-NOTICES.md](../../../../Modules/Dumplings.Plugins/THIRD-PARTY-NOTICES.md) must remain present.
6. **Secret ignore rules**: `.env` and `Secret.yaml` must stay in `.gitignore` and remain untracked.
7. **No `PackageModule` bootstrapping**: Never reintroduce `PackageModule` references in `Core/`.
8. **No large tracked test binaries**: Never commit `*.exe`, `*.msi`, `*.msix`, or `*.cab` under `Modules/Dumplings.Plugins/Tests/`.

## Pragmatic design discipline

- **Reuse bundled libraries over handmade parsers**: PowerShell 7.6 ships with .NET 10 (`System.Text.Json`, `System.Uri`, `System.Net.Http`, `System.Security.Cryptography`, `System.Formats.*`) and `Newtonsoft.Json` is already present in the PowerShell runtime. Use existing libraries instead of writing custom tokenizers or parsers.
- **Handle malformed non-critical inputs simply**: For optional/auxiliary text feeds or line-oriented data, emit a warning and skip malformed lines rather than designing elaborate fallback parsers.
- **Avoid speculative complexity**: Build for real callers and measured requirements. Reject unnecessary layers, redundant defensive branches, or contrived corner-case designs that complicate maintenance without solving an actual failure mode.
- **Keep third-party legal metadata intact**: Preserve `LICENSE`, `NOTICE`, `THIRD-PARTY-NOTICES.md`, and owner `Licenses/` files whenever adding, moving, or refactoring plugin code.
