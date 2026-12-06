# Cold and reused Core workers

Run from the repository root with PowerShell 7.4 or later and the installed Dumplings dependencies:

```powershell
./Utilities/Testing/worker-profile/Measure.ps1 -IncludeParallel
```

The harness expects the offline installer depot at `../Dumplings-TestFixtures` and the four WinSCP 6.5.5 reference manifests in the sibling `winget-pkgs` checkout. Use `-FixtureRoot` and `-WinSCPReference` for other local paths. The preset loads the exported owners and a separate hook-only probe. `settings.json` records hashes for the preset, selected owner descriptors, parser files, installers, and reference manifests. Use `-OutputDirectory` to choose a new evidence directory.

The harness starts a fresh one-worker process for each task, then a fresh process whose single worker handles all three. `-IncludeParallel` adds one process with two thread-job workers. Scenarios run one at a time and each process has a 120-second default limit.

ABC.PowerExtension runs its original task against a cached ETag match. It emits nothing. HP.HPCMSL runs its original link and changelog parsing against the saved HTML, then generates dry manifests from synthetic cached installer bytes. Static installer analysis is disabled for HP. WinSCP uses a fixture task with one user-scope Inno reference entry, a saved release description, and an actual cached installer. It generates dry manifests through the real Inno parser. The two updates must hit the dry return and produce the same four manifests per task in each layout. State bytes and absence of state logs are checked. The harness blocks the expected remote boundaries, removes credentials in the child, and points fallback HTTP proxies at a closed loopback port. It creates only disposable projects and reports. It does not install packages, deliver messages, upload manifests, or sandbox arbitrary task scripts.

## What the timers cover

`WallMs` starts before the child process launch and ends on exit. It excludes stage assembly and fixture setup. Core's `Startup` includes task planning and stops before worker startup. Core's `Imports` sums worker startup imports for Core and the selected plugins. `WorkersObserved` records the process and runspace IDs. Earlier captures from the staged import wrapper also contain per-plugin timings; the runner preset does not produce those timings. Core's `TaskExecution` includes context construction and cleanup. The task hook measures the interval from `BeforeTask` through `TaskCompleted` and records the task's position on that worker.

The `Parsing` stage includes the preset-selected installer adapter. It does not count the HP HTML parser. Serial task records can attribute the change in Core's parser counter to one task. Parallel records omit those deltas because another task can update the counter at the same time. `Manifest`, `Hash`, `Parsing`, and task intervals overlap. Summed worker times are not process wall time.

## One local run

Windows x64, PowerShell 7.6.10, Intel Core Ultra 9 275HX. Seconds are rounded from `Sandbox/Evidence/worker-startup-profile/20261204T035647190Z/measurements.json`.

| Scenario | Wall | Core startup | Core imports | Core task execution | Manifest | Inno parse |
|---|---:|---:|---:|---:|---:|---:|
| Fresh ABC | 10.486 | 2.081 | 6.914 | 0.523 | not run | not run |
| Fresh HP | 8.763 | 1.563 | 4.787 | 1.663 | 0.225 | not run |
| Fresh WinSCP | 12.556 | 1.541 | 4.729 | 5.620 | 4.046 | 3.638 |
| Three fresh runs summed | 31.805 | 5.185 | 16.431 | 7.806 | 4.270 | 3.638 |
| One reused serial worker | 12.289 | 1.514 | 4.205 | 5.825 | 3.756 | 3.326 |
| Two workers in one process | 12.293 | 1.606 | 10.295 | 6.197 | 3.469 | 2.971 |

The serial worker imported plugins once in 4.176 s, then handled ABC, HP, and WinSCP in that order. The thread jobs each spent about 5.09 s in the importer. Worker 0 ran HP, and worker 1 ran ABC followed by WinSCP. The two-worker run took about the same wall time as serial reuse and spent more total worker time importing. The 16 byte comparisons in `manifest-parity.json` matched.

## Mixed batch limits

This is one run per layout, in a fixed order, with the same staged plugin closure and a warm filesystem cache. A fresh process has a fresh PowerShell runtime, but these are not cold disk or reboot measurements. Later tasks may inherit initialized module state and JIT work. This historical run used the retired parser subprocess. The current profile enables the Inno parser in each Core worker, so use a fresh run to measure current performance. The results make a case for batching this mix. They do not establish a general throttle setting or explain the small parser timing differences.

## Parser-heavy batch

```powershell
./Utilities/Testing/worker-profile/Measure.ps1 -ParserHeavy -Rounds 3 -IncludeParallel
```

This replays one installer entry each for WinSCP 6.5.6 (Inno), Obsidian 1.12.7 (NSIS, x64 user) and FxSound 1.2.10.0 (Advanced Installer, x64 machine with an embedded MSI). The starting manifests come from versions 6.5.5, 1.12.4 and 1.2.7.0 respectively. Use `-ManifestRepo` to point to another winget-pkgs checkout. The fixture tasks bypass live version discovery and pass a verified local copy to the production update and dry submission path. They do not time network access or claim coverage of every architecture in the original tasks.

Rounds rotate which layout runs first. Each layout must invoke each expected parser once, return the pinned hash, preserve state files and generate the same YAML bytes as the initial individual run. Obsidian and FxSound also check the resulting ProductCode. All rounds use the same staged family sources and preset. See `measurements.json` for per-family parser time and worker identity, `manifest-parity.json` for byte comparisons, and `timings.csv` for batch totals in seconds. To regenerate the totals from a completed run:

```powershell
./Utilities/Testing/worker-profile/Get-RoundTiming.ps1 -Run $EvidenceDirectory
```

On the same Windows host, the three interleaved rounds in `Sandbox/Evidence/worker-startup-profile/20261204T050624681Z` produced 112 matching file comparisons. Times are seconds, with the median of the three batch totals in each column:

| Layout | Wall (range) | Core startup | Worker imports | Installer parsing |
|---|---:|---:|---:|---:|
| Three fresh processes | 46.21 (45.67 to 46.94) | 4.32 | 14.51 | 18.94 |
| One reused worker | 29.38 (27.39 to 30.82) | 1.38 | 4.05 | 19.38 |
| Two workers in one process | 19.67 (18.90 to 22.35) | 1.37 | 9.28 | 18.76 |

Across the three fresh trials the median parser intervals were 3.20 s for WinSCP, 4.83 s for Obsidian and 10.78 s for FxSound. For this workload, serial reuse cut repeated imports while leaving total parsing time about the same. Two workers paid for two imports but overlapped independent work. These are warm-cache measurements on a shared development machine. They justify batching these tasks without implying a new global throttle. Profile the staged initializers individually before changing how Core loads them.

## Which imports cost time?

```powershell
./Utilities/Testing/worker-profile/Get-PluginTiming.ps1 -Run $EvidenceDirectory -Layout Fresh
./Utilities/Testing/worker-profile/Measure-CheckoutImports.ps1 -Destination ./Sandbox/Evidence/checkout-imports -Plugin Task.Package, Content.Html
./Utilities/Testing/worker-profile/Compare-FirstAnalysis.ps1 -Before $BaselineStage -After $CandidateStage -Fixture $LocalInstaller -Destination ./Sandbox/Evidence/first-use
```

The checkout probe times the selected preset's imports in fresh processes and records the imported module names. The archived per-plugin reports timed each initializer or module under the previous loader. In those reports, `[loader]` is the remaining import time. An owner that first uses a shared assembly may also pay its initialization cost. None of these numbers measures browser startup or a remote request.

In the baseline at `Sandbox/Evidence/worker-startup-profile/20261204T052602565Z`, nine fresh Core workers spent a median 1,807 ms in staged WinGet.Analysis, 410 ms in Installer.MSI, and 319 ms in Task.InstallerCommands. In five checkout bootstraps, InstallShield led at 922 ms, followed by runtime/version types at 413 ms and MSI at 230 ms. Those figures predate runner presets.

WinGet.Analysis in a flat stage now binds its private parser modules once, on first analysis in that runspace. Four alternating pairs of fresh processes inspected the same ScreenToGif MSI twice and returned the same complete analysis hash. Median stage import fell from 5.99 to 4.65 s. The first analysis rose from 0.57 to 1.65 s. Median import plus first analysis was 6.56 versus 6.29 s under concurrent development load. Workers that never call the analyzer avoid the binding cost. Do not interpret that saving as faster MSI parsing.

On the checkout path, removing repeated forced imports reduced the InstallShield wrapper median from 164 to 28 ms. The whole family's medians (922 and 912 ms) overlapped across separate batches. Skipping compilation of its managed types broke public parameter metadata and tab completion, so the readers still compile at import. Benchmark a precompiled distribution before considering that tradeoff.

To measure memory, use the [parser retention harness](../parser-memory/README.md) for result objects and parser subprocesses, and the [task soak](../task-memory/README.md) for scheduler retention. The [manual Windows workflow](../../../.github/workflows/worker-memory-profile.yml) runs the checkout import profile and soak without submitting packages.

The local replay of that workflow's 4,200 unchanged PackageTasks ran for 298 s across two checkout workers, 2,100 tasks each. It produced 4,200 successful status records, disposed all task artifact owners and left no thread jobs. The checkpoint after shutdown is the only one that forced GC:

| Checkpoint | Managed estimate (MiB) | Private bytes (MiB) | Working set (MiB) |
|---|---:|---:|---:|
| After planning | 46.4 | 125.1 | 229.3 |
| After 2,100 tasks | 278.6 | 392.6 | 531.7 |
| After 4,200 tasks | 277.8 | 445.6 | 585.0 |
| Runner returned | 294.3 | 453.6 | 594.2 |
| After diagnostic GC | 59.9 | 408.9 | 548.2 |

Peak process working set was 596.4 MiB. None of the 263 sampled task contexts or payloads survived runner return, even before the diagnostic GC. Most of the remaining committed process memory did not return to Windows immediately. These figures cover real scheduler, state comparison and teardown with local fixture data. They exclude live network calls, browsers, submission and installer subprocesses, so they are not a hosted runner memory budget. Per-checkpoint evidence is in `Sandbox/Evidence/task-memory/package-4200-collect-final/samples.jsonl`.

A separate 4,200-SimpleTask run inspected managed roots after shutdown. It found no scheduler, plugin registry or task scope still rooted. The published status dictionary retained 4,200 records (about 4 MiB), and PowerShell's script cache retained a larger graph (about 22 MiB). Those sizes are inclusive and may overlap. See `Sandbox/Evidence/task-memory/checkout-4200-heap-isolated/post-gc-heap.json` for the root paths.
