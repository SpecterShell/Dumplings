# Dumplings

Dumplings checks Windows software releases and prepares updates for [winget-pkgs](https://github.com/microsoft/winget-pkgs). This repository contains the package tasks and application preset. [Core](https://github.com/SpecterShell/Dumplings.Core) runs the tasks, while [Dumplings.Plugins](https://github.com/SpecterShell/Dumplings.Plugins) supplies task providers, source readers, installer parsers, and WinGet services.

## Getting started

Use Windows, Git, and PowerShell 7.6 or later (PowerShell 7.6 LTS).

```powershell
git clone --recurse-submodules https://github.com/SpecterShell/Dumplings.git
Set-Location Dumplings
.\Core\Index.ps1 -Name Adobe.WorkfrontProof -Dry -PassThru -EnableWrite $false -EnableMessage $false -EnableSubmit $false
```

`.\Core\Host.ps1` is the primary Cordis plugin host entrypoint (supporting `-PatchPath` overlays, `-DumpConfig` composition audits, and cold `[ArgumentCompleter]` tab completion), and `.\Core\Index.ps1` boots it with the `Runner.TaskLoop` task-runner arguments. The root `Preset.yaml` also wires the five `Host.*` Cordis plugins (`Host.Environment`, `Host.Preferences`, `Host.Secrets`, `Host.Logging`, `Host.Telemetry`).

For an existing clone, run `git submodule update --init --recursive`. Core installs missing external modules listed in [Preference.yaml](Preference.yaml). [PowerShellModules.psd1](PowerShellModules.psd1) records the versions used by the dependency cache and standalone examples.

Generate review manifests without submitting a pull request:

```powershell
.\Core\Index.ps1 -Name Adobe.WorkfrontProof -Force -EnableSubmit -Dry -EnableWrite $false -EnableMessage $false
```

The ordinary submission path writes to `Outputs/WinGet`. Explicitly bound publication services can use a different output layout. Each runner start clears `Outputs`, including in dry mode, so retain needed artifacts elsewhere before another run. `-Dry` does not disable legacy state writes or messaging. Keep the overrides above during initial checks. They do not sandbox arbitrary task code.

Omit `-Name` to select all tasks. Use `-ThrottleLimit` to control concurrency. Enable persistence, notifications, or real submission only after reviewing the [runner options](https://github.com/SpecterShell/Dumplings.Core#usage) and the task output.

## Configuration

Run from the repository root.

| File | Purpose |
| --- | --- |
| [Preset.yaml](Preset.yaml) | Trusted stores, `core:include` bundles (`Presets/{core,parsers,gpl-parsers}.yaml`), selected plugins, instance configuration, and service bindings. |
| [Preference.yaml](Preference.yaml) | Runner controls and task effect preferences. |
| `Tasks/<task>/Config.yaml` | Task type, source options, dependencies, and package policy. |
| `Secret.yaml` or `DUMPLINGS_SECRET` | Task secrets loaded by Core. Keep them out of Git. |

Adding a directory under `Modules` does not load its code. Register stores and select owners through the [plugin loading workflow](.agents/skills/use-dumplings-functions/references/plugin-loading.md). A command-only standalone import does not activate configured services or runner hooks.

GitHub API calls use `GH_DUMPLINGS_TOKEN` unless a token is passed explicitly. Keep tokens in the environment or an ignored `.env`, never in the preset or task state. The [Core guide](https://github.com/SpecterShell/Dumplings.Core#usage) covers preference, secret, `DUMPLINGS_ASSEMBLY_CACHE`, `DUMPLINGS_NUGET_CACHE`, and `-WorkerIsolation` options. Each transport plugin documents its own credentials.

## Writing tasks

A task has a `Config.yaml` and a `Script.ps1` receiving `param($Context)`. Task commands compare a candidate release, adopt the accepted result, and perform enabled effects. Declare producer dependencies with `DependsOn`. Use the state and `Ice.ps1` workflow when metadata needs a later retry.

- [Write or review a task](.agents/skills/author-dumplings-task/SKILL.md)
- [Use shared functions and load plugins](.agents/skills/use-dumplings-functions/SKILL.md)
- [Inspect an installer](.agents/skills/analyze-winget-installer/SKILL.md)
- [Author a WinGet manifest](.agents/skills/author-winget-manifest/SKILL.md)

Never execute an unknown installer on the host. Complete the documented VM validation before submitting a new or changed installer route.

## Development

Core and the plugin store are independently versioned submodules. Review their diffs separately from this repository. See [AGENTS.md](AGENTS.md) for contribution constraints and [Develop Core and plugins](.agents/skills/develop-dumplings-core-and-plugins/SKILL.md) for framework, plugin, preset, and release workflows.

Run offline plugin regressions without task execution or fixture downloads:

```powershell
.\Utilities\Testing\Invoke-Regression.ps1 -Component Plugins -Offline
```

See [Testing](Utilities/Testing/README.md) for Core tests, owner suites, conformance checks, and benchmarks. The scheduled [Automation workflow](.github/workflows/automation.yml) runs real tasks and can write state or submit manifests.

## License

The root project is [MIT licensed](LICENSE). [Core](https://github.com/SpecterShell/Dumplings.Core/blob/main/LICENSE) and [Dumplings.Plugins](https://github.com/SpecterShell/Dumplings.Plugins/blob/main/LICENSE) have their own licenses. Redistributed plugins and dependencies retain their [file-specific terms](https://github.com/SpecterShell/Dumplings.Plugins/blob/main/THIRD-PARTY-NOTICES.md).
