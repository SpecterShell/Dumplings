# Regression and performance tools

For bulk `.psd1` formatting, start `pwsh -NoProfile` outside the editor and format a candidate copy. Before replacing the original, compare the PowerShell parse trees, non-layout tokens (including comments), imported values, and key order. Parse and import the saved result in another fresh process. A successful import alone does not detect a removed entry or a reordered list.

Use [`Invoke-Regression.ps1`](Invoke-Regression.ps1) with `-Component Core` or `-Component Plugins`. It writes reports under `Outputs/Tests`. The plugin run discovers store suites under `Modules/Dumplings.Plugins/Tests` and owner suites under `Plugins/<id>/Tests` in that store. `-Offline` selects plugin tests tagged `Unit`, excludes `RealFixture`, and prevents downloads. The offline runner uses an empty temporary fixture cache unless you set `DUMPLINGS_TEST_FIXTURE_ROOT`. Both modes exclude `Live` tests.

Test dependencies are pinned in `Modules.psd1`. `Invoke-Regression.ps1` requires Pester 6.3.0 because 6.2.0 dot-sources the wrapper inside `Invoke-InNewScriptScope`, binding its `$p` and `$d` parameters in the caller's scope: a caller that keeps a path in `$p` finds it replaced by the path to Pester's script, and a second run in one session discovers no tests. 6.3.0 invokes the wrapper instead. Runtime dependencies remain in the root `PowerShellModules.psd1`. The draft [flat conformance workflow](../../.github/workflows/flat-plugin-conformance.yml) uses pinned caches and offline replays with read-only repository permissions. The [Test workflow](../../.github/workflows/test.yml) instead runs live tasks and can commit task state.

Use PowerShell 7.6 LTS for routine runs. `Invoke-Regression.ps1` uses the PowerShell process that starts it, so use the path to the specific `pwsh` executable if comparing builds or preview releases. Keep separate reports when running multiple hosts because the runner uses the same report filename.

## Staged conformance

Use [`New-DumplingsPluginStage.ps1`](New-DumplingsPluginStage.ps1) to export a store to a new destination outside the checkout store. It copies the selected owners and their dependencies under `Plugins/`. Use `-IncludeDevelopment` for owner tests and tools, or `-IncludeCore` for clients that need the host. [`New-DumplingsGitHubReleaseStage.ps1`](New-DumplingsGitHubReleaseStage.ps1) selects `Source.GitHubRelease` through the same builder for the [Prism replay](../../Conformance/task-migrations/prism-source/Replay-Staged.ps1).

For parser packaging, run the preset and MSI relocation conformance suites under `Conformance/flat-plugins/`. Set `DUMPLINGS_TEST_OFFLINE=1` and point at a provisioned fixture cache. Report real-fixture skips separately from the stage and import results.

## Installer module exports

From the repository root, build a parser directory or ZIP:

```powershell
$Stage = ./Utilities/Testing/New-DumplingsPluginStage.ps1 -Plugin Installer.Burn -Destination ./Sandbox/BurnStage
. (Join-Path $Stage.FullName 'Import-Plugins.ps1')
./Modules/Dumplings.Plugins/Utilities/Export-InstallerPluginArchive.ps1 -Plugin Installer.Burn -Destination ./Sandbox/Burn.zip -CorePath ./Core
```

The archive destination must be a new file in an existing directory. Both outputs keep owner paths under `Plugins/` and include the root `Import-Plugins.ps1` command loader. To register the standalone Burn family, pass the exported `Plugins/Installer.Burn/Installer.Burn.psd1` to `Import-InstallerFamilyPlugin`. For configured runtime instances, register the exported store in a Core preset instead.

## PowerShell formatting

Use [OTBS.psd1](OTBS.psd1) with PSScriptAnalyzer's `Invoke-Formatter` for `.ps1` and `.psm1` sources. It keeps opening braces on the statement line, uses `} else {` and `} catch {`, and follows the repository's two-space indentation. To preview a file from the repository root:

```powershell
Invoke-Formatter -Settings ./Utilities/Testing/OTBS.psd1 -ScriptDefinition (Get-Content -LiteralPath ./Core/Index.ps1 -Raw)
```

## Benchmarking

```powershell
./Utilities/Testing/Measure-Dumplings.ps1 -Samples 3 -OutputPath ./Outputs/after.json
./Utilities/Testing/Measure-Dumplings.ps1 -RepositoryPath C:/Checkouts/Dumplings-Before -Scenario Independent,Dependencies -Samples 3 -OutputPath ./Outputs/before.json
./Utilities/Testing/Measure-Dumplings.ps1 -Scenario Parser -InstallerPath C:/Fixtures/setup.exe -ParserCommand Get-CreateInstallInfo -Samples 3
```

Every sample runs in a fresh PowerShell process. Synthetic task roots contain no real task state and invoke no external services. The manifest workload uses supplied hashes and disables installer analysis. The parser workload is static. The harness deletes its own temporary directories after recording elapsed milliseconds and peak process working set. Compare medians from repeated runs on an otherwise idle machine. These measurements include module startup and are not CI timing thresholds or whole-machine memory measurements.

The dependency workload includes a slow provider, six consumers and a separate fast-provider chain. This tests whether blocked consumers delay work whose dependencies have already completed. Every sample asserts that all 17 tasks actually succeeded before accepting its timing.

### Initial measurements

Three isolated samples per case on September 22, 2026, repeated after the fixture suites finished, produced these median elapsed times. They measure synthetic graphs on one host and do not represent production-network workloads.

| Synthetic workload | Workers | Before | After |
| --- | --- | --- | --- |
| Independent tasks | 1 | 2.904 s | 3.087 s |
| Independent tasks | 4 | 1.679 s | 1.661 s |
| Dependency graph | 1 | 2.908 s | 3.104 s |
| Dependency graph | 4 | 2.433 s | 1.984 s |

The ready scheduler shortened the dependency-heavy four-worker case by about 18%. Initial C# compilation added about 0.2 seconds and 60 MiB to these small Core-only processes. Independent startup did not improve. These measurements do not show the memory impact on a complete automation run.

`Get-TaskMechanicsInventory.ps1` groups repeated AST command/parameter shapes and reports task names and source line numbers. It neither prints argument values nor changes scripts. Review actual request headers, authentication and freshness requirements before sharing a publisher fetch. Similar command shapes alone do not justify a provider task.

Use `Get-TaskMechanicsInventory.ps1 -InstallerTracking` to find direct legacy validator reads and calls to either `Get-DumplingsTaskUpdate -InstallerTracking` or the class method. The report names each matching script, including alternate scripts, and lists the fields it accesses. Inspect the script before migrating: computed keys can escape detection, and a validator read need not be the task's update gate. The offline migration replays under `Conformance/task-migrations` exercise task decisions without publishing or contacting vendors.

## Profile selected NSIS extraction

[Measure-UnityEditorExtraction.ps1](Measure-UnityEditorExtraction.ps1) measures command catalog decoding, state initialization, filename selection, collision mapping, and the selected payload read and write. Run it in a fresh PowerShell process with the cached Unity Editor 2022.3.62f1 fixture. Each trial needs a new output directory so an existing DLL cannot change the collision decision.

```powershell
$Installer = '../Dumplings-TestFixtures/Installers/NSIS/Unity.Unity.2022/2022.3.62f1/UnitySetup64-2022.3.62f1.exe'
pwsh -NoProfile -File ./Utilities/Testing/Measure-UnityEditorExtraction.ps1 -InstallerPath $Installer -OutputDirectory ./Sandbox/Evidence/unity-selection/trial-1
```

Pass `-ParserRoot` to compare a separate store containing the NSIS and Toolkit owners under `Plugins/`. Alternate checkouts across trials. Each output directory contains the selected member and a JSON report with elapsed time and cumulative managed allocations per phase. Fixture verification, module import and the final output hash are outside the timers.
