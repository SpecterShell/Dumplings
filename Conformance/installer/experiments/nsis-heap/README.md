# NSIS live heap experiment

Run from the Dumplings root on Windows with x64 PowerShell 7.4+ and the .NET 10 SDK. The fixture files come from the local `Dumplings-TestFixtures` cache. The script pins their SHA-256 and length. `dotnet build` restores the pinned ClrMD package if needed. The inspector uses the local `mscordaccore.dll` from the running PowerShell distribution, not a symbol server. Only the PowerShell parser runs. The fixtures are never executed.

```powershell
./Conformance/installer/experiments/nsis-heap/Measure-NsisHeap.ps1 `
  -OutputDirectory "Sandbox/Evidence/nsis-native-experiments/heap/run-$(Get-Date -Format yyyyMMdd-HHmmss)" `
  -VerifyOriginal
```

Use `-Fixture DBeaver` or `-Fixture Tencent` to run one sample. `-CensusOnly` records checkpoints and stops before attaching. To capture after a census, repeat the command with the same output directory and `-Resume`, without `-CensusOnly`. Use a new output directory to repeat a completed capture.

## What is measured

The runner exports a standalone NSIS stage, copies it, and inserts instrumentation only into the copied simulator. The fork checkpoint runs after it has enqueued every actual alternative. The pre-merge checkpoint runs before it constructs the merge argument. The census counts distinct state references across nested simulator frames, including the merge targets and current locals. Queue and terminal counts may alias a local state. A fixture that never forks has no pre-merge; Tencent also records unbranched segment exits and the end of simulation.

The script forces a compacting generation-2 collection at every checkpoint. It selects the first fork, the highest distinct state count, the highest post-GC occupied heap at a checkpoint, and the pre-merge with the most terminal states. The capture run parks at those same events and requires its checkpoint counts and simulated frames to match the census. ClrMD suspends the fresh PowerShell process, uses GC roots and managed references to build graphs, and resumes it before parsing continues. The runner compares full inspection JSON between census and capture; `-VerifyOriginal` also compares the unmodified stage.

Each `*-heap.json` reports shallow object sizes, deduplicated reachable bytes, dominant types, and shortest paths from CLR stack roots to grouped objects. The state graph includes objects reachable through its properties. Subtracting the shared fields or the merge targets removes the objects reachable from those groups; it is not a dominator or exclusive retained-size calculation. Groups overlap and cannot be added. The marker labels existing references, then the analyzer excludes the marker and its arrays from its independent root walk and stack paths. `StateRootsReachedWithoutMarker` distinguishes independently rooted states from any held only for the measurement.

These are sampled managed-heap measurements under forced GC, not natural process peaks, private bytes, allocation totals, or wall-clock benchmarks. They exclude native decoder allocations and do not sample temporary copies created between checkpoints. The evidence contains counts, types, and addresses from the experiment, not a process dump or extracted payload.

## What the two fixtures showed

DBeaver 26.1.3 reached 18 distinct states across nested simulator frames. Its largest pre-merge checkpoint still held 16 terminal states plus the merge target. The shared entries and strings block each had one instance. Most of the state graph was virtual filesystem records and strings, not copies of archive buffers.

Tencent Meeting 3.44.10.457 took no forks with default options or with `Architecture=x64`. At the end of the x64 simulation its single state's virtual filesystem graph reached 74.2 MB, including 63.5 MB of managed strings. The 16-path limit is per code-segment invocation. The 4 MiB virtual-file content limit applies to individual content and handle operations. Neither is a process-heap or total filesystem-record budget.
