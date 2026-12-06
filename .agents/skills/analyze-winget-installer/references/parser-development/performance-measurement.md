# Performance measurement and retention

Use this procedure with the [optimization guide](performance.md). Save raw traces and comparisons through the [evidence workflow](../workflows/evidence.md), then keep only the decision and meaningful deltas in chat.

## Define the workload

Pin the installer length and SHA-256, selected operation and member names, plugin set, source revision or staged source hashes, PowerShell and .NET versions, and worker configuration. Compare frozen baseline and candidate stages with the same dependencies. A fresh export can accidentally include unrelated edits from another session.

Measure registration and startup separately from cold inspection, warm inspection, and selected extraction. Include representative historical and current layouts, a large payload, and a simulation-heavy case where applicable. More installers from one vendor do not substitute for different structures. For NSIS, Unity Editor exercises a multi-gigabyte layout that Unity Hub does not represent. Test split media separately with fixtures that actually span files.

Warm the code before steady-state samples. Alternate baseline and candidate order when the shared host is noisy, and retain individual samples and sample counts. Keep instrumented phase runs separate from uninstrumented whole operations. Compare equal lifetimes, such as reused managed database against reused native database, before drawing conclusions about implementations.

## Record distinct memory measures

| Measure | Interpretation |
| --- | --- |
| Cumulative managed allocation | Allocation traffic during the operation, including objects later collected. It can exceed installed RAM over time. |
| Managed heap after releasing results and diagnostic GC | Live managed data at that checkpoint. It excludes native allocations and does not explain its own roots. |
| Peak working set | Highest observed resident process footprint, including runtime and imported plugins. |
| Peak private bytes or commit | Private committed process memory. A post-GC sample is not a peak measurement. |
| Temporary disk peak | Owned spool, extracted metadata, and partial output held during the operation. |
| Network bytes and requests | Actual transferred ranges and request count, including retries. |

Record elapsed and process CPU time alongside these measures. `GC.GetAllocatedBytesForCurrentThread()` omits work done on other threads. Process-wide allocation counters include concurrent work. Use an isolated host or identify that attribution limit, and do not compare managed-only counters as if they included a native library's memory.

Use lifetime peak counters in a fresh process or sample the operation explicitly. The highest observed value in one sampled run is not a proven memory ceiling. Serialization, fixture hashing, test setup, and instrumentation can distort the interval if included on only one side.

## Trace retained memory

First repeat a cheap operation through the same adapter and runspace lifecycle as production. Drop the result, dispose pipelines, readers, and runspaces, then take diagnostic post-GC checkpoints. Compare a no-op, import-only, bounded read, structural decode, and full inspection to locate where growth begins.

Track weak references to results and suspected contexts. If memory still grows, inspect heap roots; do not assume the last parser object is responsible. Weak references clearing does not prove that type tables, script caches, native buffers, or other graphs were released.

In the Inno investigation, fresh private runspaces were disposed, but PowerShell's member binders retained their distinct extended type tables through DLR rule caches. A shared read-only default `TypeTable` removed the observed table-per-call growth. This was separate from allocation reduction and did not reuse parser runspaces. The supported implementation is in [the independent installer invoker](../../../../../Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Invoke-IndependentInstallerCommand.ps1).

Apply that option only to imports that do not install or mutate type data. Keep custom mutable type metadata isolated. Do not clear standard type data as a production shortcut, depend on private engine cache eviction, or describe the fix as a general cure for runspace leaks.

Run enough repeated calls to distinguish warmup from continuing growth. The Inno comparison used five warmups and 128 measured calls, with the final 32 post-GC samples reported separately. Forced GC is useful for this diagnostic experiment. It belongs outside normal throughput measurements and must not become production cleanup after every parse.

## Test worker and plugin lifetimes

Measure a selected family alone, then reused workers and concurrent workers under the actual preset. Attribute registration, imports, parsing, result serialization, and worker disposal separately. A family that fits below 512 MiB in a fresh process may exceed the runner budget when browsers, caches, other plugins, or multiple extractions coexist.

Check owned scratch files after success and after malformed input, checksum failure, output-limit failure, and cancellation where supported. Confirm that caller-owned streams and returned file handles remain usable. Release or recycle at the existing lifecycle boundary; do not add arbitrary GC calls or delete files still referenced by the result.

## Publish a reproducible comparison

Record the baseline and candidate counters, parity results, normalization rules, and coverage limits. Include failures that remain unchanged. Keep complete parser JSON, extraction manifests, source hashes, traces, and profiler output under `Sandbox/Evidence/<PackageIdentifier>/<UTC-run-id>/` using the canonical evidence layout. Do not add secrets, machine-specific paths, or downloaded installers to committed benchmark reports.

Report allocation reduction, time reduction, and resident-memory reduction separately. If time ranges overlap or a result regresses, say so. Keep a useful allocation fix without claiming an unmeasured throughput gain. The [measured results](performance-results.md) show both outcomes.
