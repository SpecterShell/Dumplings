# NSIS prebuilt helper experiment

Run on Windows with PowerShell 7.4 or newer, an installed .NET SDK for the runtime that PowerShell uses, and the pinned fixtures from the local `Dumplings-TestFixtures` cache. Nothing downloads or executes an installer.

```powershell
./Conformance/installer/experiments/nsis-prebuild/Invoke-Experiment.ps1 -Pairs 1 -WarmCalls 1
./Conformance/installer/experiments/nsis-prebuild/Summarize-Experiment.ps1 -RunDirectory <reported-path>
```

`-Key bongocat` selects a quick in-process smoke case. Pass the mutex name used by other experiments with `-PerformanceMutex`. The default is `Local\Dumplings-NSIS-Native-Performance`. It serializes cooperating runners, not arbitrary host activity. `-WaitForPeerExperiments` also waits for visible heap, replay, and integration experiment processes before taking the lock. `-PreparedStages` reuses and verifies the DLLs from a prior run directory.

The experiment copies the checkout's NSIS stage. The stock and prebuilt variants use the same source files. Each stock compilation group gets its own Release DLL, built offline against the local .NET framework and PowerShell assembly. The builder reads the staged branch-copy loader to check its source list. If it includes `NsisFileFact.cs`, both types go into `NsisBranchCopy.dll`; no second DLL contains the file-fact type. Scratch stages replace source compilation with DLL loading at the same lazy call sites. These are ordinary IL assemblies, with neither ReadyToRun nor NativeAOT.

In-process timings call the plugin's public `Invoke-NSISInstallerCommand` in a fresh host. Cold includes plugin import and its first call but excludes starting PowerShell. Warm calls follow in the same host and create new parser runspaces while reusing process-wide managed types. Full JSON output is captured and compared in other processes. The timed hosts do not serialize it.

Elapsed time uses a monotonic stopwatch. CPU is elapsed user plus kernel processor time for a process, so it can exceed wall time. Private memory is sampled private committed bytes (`PrivateMemorySize64`). Working set is sampled resident bytes (`WorkingSet64`), including shareable pages. The experiment reports the largest poll within each timed call and retains the OS process-lifetime working-set high-water separately. Short transients between polls can be missed.

The run directory contains fixture and assembly hashes, full results, structural parity checks, timing samples, memory polls, and loaded assembly witnesses. A warm call may still differ because stock compiler defaults and the SDK's Release code generation are not necessarily the same. Compiler cost, filesystem caching, tiered JIT, GC, and shared-host activity all affect the samples. Use repeated pairs before drawing a performance conclusion.
