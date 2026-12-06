# Core task memory soak

Run from the repository root in PowerShell 7.4 or later with `powershell-yaml` and `PowerHTML` already installed. The default uses the checkout loader, two thread-job workers and no `-PassThru`, like the scheduled workflow. The harness copies the current Core and module sources, including local changes, into a fresh directory under `Sandbox`. It records their hashes and never runs the checkout's real task catalog.

```powershell
& ./Utilities/Testing/task-memory/Measure-TaskMemory.ps1
```

The default workload is 4,200 `SimpleTask` instances in 1,050 four-task dependency chains. Each invocation parses one small local JSON fixture and registers a 32 KiB payload with its Core resource scope. The child runs without a profile or checkout secrets, in dry mode, with writing, messaging and submission disabled. Its temp directory and the status report from the checkout's `Messaging.Core` hooks stay in scratch. The workload performs no remote requests and does not exercise live task sources, browsers, installer parsers, or actual dispatch. The optional `-Layout Staged` exports just the `Task.Simple` dependency closure for comparison. Both layouts load the same hook-only probe from a separate scratch store.

The harness checks that every task succeeds exactly once, every payload is disposed, each worker runs work under a distinct runspace, and all jobs and the run's cache are gone after shutdown. The checkout run must also report one real status record per task. The default child budget is 600 seconds. Use `-TaskCount`, `-Workers`, `-SampleEvery`, and `-OutputDirectory` to vary the workload or choose a fresh evidence directory.

Use `-TaskType PackageTask -TaskCount 512 -SampleEvery 64` for a checkout run with actual package contexts. Each package task reads a local `State.yaml`, compares it to an unchanged candidate from the JSON fixture, and completes the ordinary decision with no dispatch. The completion hook also checks that the real package artifact owner has already been disposed. This variant does not measure installer tracking, download, or submission.

## Reading the samples

`samples.jsonl` records memory after planning, at worker start and stop, in task batches, and after the runner returns. It reports Windows private committed bytes, current resident working set, the process lifetime peak working set, and CLR counters. The live estimate from `GC.GetTotalMemory(false)` may include garbage that has not yet been collected; the last-GC heap and fragmentation refer to an earlier collection. Allocated bytes are cumulative. The probe starts with the first invocation and samples every 16th start thereafter, using weak references so it does not keep the task or payload alive. `scheduler.json` and `Outputs/Status/status.json` capture outcomes in scratch. `failures.jsonl`, if present, contains the first ten task failures.

Add `-CollectAfterRun` in CI to get separate `after-run` and `post-gc` samples without installing the heap inspector. The child takes the natural shutdown sample first, checks teardown, then performs two blocking full collections with finalizers drained between them. `summary.json` exposes `PostRunManagedEstimate` and `PostGcManagedEstimate` in bytes. Use `after-run.Ms` from `samples.jsonl` if the reported duration should exclude the forced checkpoint.

For root attribution, build the optional Windows ClrMD helper with .NET 10 and an already cached `Microsoft.Diagnostics.Runtime` package, then rerun in a fresh process:

```powershell
$artifacts = Join-Path $PWD Sandbox/Evidence/task-memory/heap-build
dotnet build ./Utilities/Testing/task-memory/heap/TaskMemoryHeap.csproj -c Release `
  --artifacts-path $artifacts --source "$HOME/.nuget/packages" -p:NuGetAudit=false
& ./Utilities/Testing/task-memory/Measure-TaskMemory.ps1 `
  -HeapInspector (Join-Path $artifacts 'bin/TaskMemoryHeap/release/TaskMemoryHeap.dll')
```

The inspector suspends the child after planning, halfway through the work, at the final completion, at runner shutdown, and after a forced full collection following runner return. This run is for diagnosis (it does not benchmark timing). Each `*-heap.json` separates occupied object bytes from objects reachable from enumerated CLR roots. The selected groups report inclusive reachability (leaving exclusive retained size unmeasured); groups may overlap. No collection is forced in the normal soak or in production.
