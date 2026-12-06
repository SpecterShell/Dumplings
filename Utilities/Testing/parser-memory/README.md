# Parser memory retention

Run from the Dumplings root with PowerShell 7.4 or later on Windows. The default workload is four pinned installers and one warmup pass followed by four measured passes. All files must already be in the durable fixture cache. The driver verifies their SHA-256 hashes before it starts and does not download or execute any installer or payload.

```powershell
./Utilities/Testing/parser-memory/Measure-ParserMemory.ps1 -OutputDirectory ./Sandbox/Evidence/parser-memory-local
./Utilities/Testing/parser-memory/Get-ParserMemorySummary.ps1 -RunDirectory ./Sandbox/Evidence/parser-memory-local
```

Use a fresh output directory. To run just one input, pass a fixture ID from [Fixtures.psd1](Fixtures.psd1), for example `-Fixture QtOnline -Passes 2`. `-FixtureRoot` overrides the normal fixture cache path. `-Mode` and `-Policy` can narrow the run without changing the fixture order or parse arguments.

For a longer single-installer comparison:

```powershell
./Utilities/Testing/parser-memory/Measure-ParserMemory.ps1 -OutputDirectory ./Sandbox/Evidence/parser-memory-long -Fixture ConnectionEmulator -Mode Plugin,ReusedSession -Policy FullGc -WarmupPasses 5 -Passes 128
```

Add `-GcDumpTool <path-to-dotnet-gcdump.exe>` to collect managed type snapshots after warmup and after the final measured parse. The tool triggers an additional GC at those checkpoints and is never run in the natural series or production. Inspect saved dumps with `dotnet-gcdump report <file>`. Type counts show what grew, but they do not by themselves identify a retaining root.

## Routes

Each route and collection policy runs in its own long-lived PowerShell host. The input order repeats unchanged. `Plugin` invokes the staged opt-in adapter's `Inspect` callback directly, without a separate probe. This reuses the host and descriptor. The adapter opens and disposes a private runspace per call. Inno shares only the default PowerShell type metadata across those runspaces. `ReusedSession` is a control that keeps one runspace and the same staged native parser modules loaded between calls.

Each route performs one static inspection with the same options. The summary compares five scalar identity fields without serializing the full result. Historical runs also measured the retired JSON parser subprocess. The current harness no longer offers that route.

## Inno loader investigation

Resolving the input path or projecting PE resource fields into PowerShell objects reproduced the drift without decoding the Inno loader table. Reading the same PE resources in managed code alone did not. After full collection, [PowerShell's member binders](https://github.com/PowerShell/PowerShell/blob/v7.6.10/src/System.Management.Automation/engine/runtime/Binding/Binders.cs#L5256-L5266) still held dynamic call rules whose closure constants referenced the disposed runspaces' `TypeTable` objects. A separate full-inspection heap trace counted 2 live type tables after one parse, 33 after 32 and 129 after 128. The parser results and runspaces themselves need not remain alive for this to happen.

The adapter gives each new runspace the same default type table through [PowerShell's session initialization API](https://github.com/PowerShell/PowerShell/blob/v7.6.10/src/System.Management.Automation/engine/InitialSessionState.cs#L3542). Parser variables, loaded modules and error history stay local to each call.

On Windows with PowerShell 7.6.10, five warmups followed by 128 inspections of the pinned ConnectionEmulator fixture gave these full-GC managed heap sizes:

| Measured pass | Before | Shared type table |
| ---: | ---: | ---: |
| 32 | 53.81 MiB | 39.52 MiB |
| 64 | 65.67 MiB | 39.47 MiB |
| 96 | 77.19 MiB | 39.47 MiB |
| 128 | 86.91 MiB | 39.47 MiB |

The last 32 fixed samples ranged from 39.39 to 39.47 MiB. A separate [heap inspection](heap/README.md) found two live type tables at passes 1, 32 and 128 after the fix. This measures retention for a repeated fixture with one loaded adapter. It does not measure natural-GC peaks or the memory budget for concurrent tasks on a hosted runner.

## Inno allocation profile

Run [Measure-InnoAllocationPhases.ps1](Measure-InnoAllocationPhases.ps1) in a fresh PowerShell process against a frozen single-Inno run directory. The profiler separates private runspace startup and shared imports, the native Inno module import, and inspection. After inspection it separately replays catalog reading and resolution of every layout. These controls explain import costs and must not be added to the parse total.

```powershell
pwsh -NoProfile -File ./Utilities/Testing/parser-memory/Measure-InnoAllocationPhases.ps1 -RunDirectory ./Sandbox/Evidence/parser-memory-long
```

On the ConnectionEmulator fixture, the old module expanded 106 historical descriptors at every fresh import. Resolving them in isolation allocated 139.7 MiB. Reading the catalog data file took 4.7 MiB. The parser now selects a raw catalog row and resolves only that layout on first use. Each operation still gets its own validation state, and the catalog test independently resolves all 106 rows.

| Phase | Eager catalog | Selected layout |
| --- | ---: | ---: |
| Runspace and shared module imports | 3.3 MiB | 3.3 MiB |
| Inno module import | 147.9 MiB | 8.3 MiB |
| Inspect after import | 42.4 MiB | 43.8 MiB |
| Full adapter, mean allocated per inspection | 192.5 MiB | 54.9 MiB |
| Full adapter, median inspection time | 422 ms | 277 ms |

Phase values average seven warm samples. The full adapter figures come from separate 128-parse traces after five warmups, with no phase instrumentation. The last 32 post-GC readings on the optimized build ranged from 39.318 to 39.326 MiB. Full inspection results also matched across builds on ConnectionEmulator 1.9, an Inno 3.0.7 ANSI fixture, and an Inno 7.2.0 preview Zstandard fixture. Timings are local observations and do not represent CI thresholds.

### Where inspection allocates

[Measure-InnoInspection.ps1](Measure-InnoInspection.ps1) instruments a copy of a frozen adapter. It reports bytes allocated inside each selected function and its descendants. Do not add a parent's inclusive bytes to its children's. Pass `-Function` to narrow the profile to a decoder or reader. Compare uninstrumented runs for the full cost.

```powershell
pwsh -NoProfile -File ./Utilities/Testing/parser-memory/Measure-InnoInspection.ps1 -RunDirectory ./Sandbox/Evidence/parser-memory-long -OutputDirectory ./Sandbox/Evidence/inno-inspection
```

| Connection Emulator 1.9 | Before | After |
| --- | ---: | ---: |
| Read and decompress header, inclusive | 23.42 MiB | 12.15 MiB |
| Locate and parse file records, inclusive | 12.31 MiB | 5.10 MiB |
| Inspection after import, no function instrumentation | 43.72 MiB | 25.20 MiB |
| Full adapter, mean of 128 parses | 54.94 MiB | 36.48 MiB |

The header decoder used to grow a `MemoryStream` and copy the result. Unknown-length byte reads now collect bounded segments and allocate the contiguous result once. File record detection copies candidate offsets to an integer array and sorts it without a PowerShell pipeline. The final build matched the baseline on all three fixtures above and on the Inno 1.3.26 ANSI fixture.

The final 32 post-GC samples ranged from 39.239 to 39.247 MiB. The 128-parse median rose from 243 to 283 ms (309 ms in a separate optimized run). Four shorter alternating adapter runs had medians of 408, 405, 433 and 361 ms (before, after, after, before). In contrast, when the native module was already loaded, mean process CPU per inspection fell from 283-288 to 253-255 ms across four runs. Use these changes to reduce allocation pressure. Measure throughput on the target runner before changing worker counts.

In a separate 128-parse comparison with natural GC on the same two frozen builds, allocation averaged 55.0 versus 36.5 MiB. Gen 2 collections fell from 68 to 33. The highest managed reading sampled after a parse went from 105.9 to 95.0 MiB, while peak process working set rose from 374.5 to 380.7 MiB. A smaller allocation total does not imply a lower peak working set.

## Other private-runspace adapters

Six probe/inspect cycles on pinned fixtures left 6 to 12 distinct type tables alive per family before sharing. With one default table owned by each loaded adapter, every tested family retained one. The ten families were Advanced Installer, Burn, InstallShield, MSI, MSIX, NSIS, Qt Installer Framework, Setup Factory, Squirrel and Wise. This counts type tables after full GC without measuring the total live managed heap.

For a longer Setup Factory check, use `-Fixture OutCall -Mode Plugin -Policy FullGc -WarmupPasses 5 -Passes 128`. The last 32 managed heap readings ranged from 39.304 to 39.313 MiB.

The [follow-up audit](../../../Conformance/flat-plugins/NativePluginTypeTable.md) verified 22 more manifest-driven adapters in 34 pinned real or controlled-builder cases. After three probe/inspect cycles and one unrelated-file probe, stock stages retained six or seven distinct tables per case; the opted-in production exports retained one, including after expansion. Probe and inspection outputs matched, as did the paths, sizes, and SHA-256 values of all 45 files from 33 expansion cases.

The remaining native adapter, InstallAware, now shares its table too. Three probe/inspect cycles and one extraction on Maestro Årsoppgjør 2025 (38.05.60) left seven distinct live tables with the stock setting and one with sharing. The full inspection JSON and extracted `mia.lib` matched. Earlier synthetic controls still cover rejection of a generic 7z overlay. See the [adapter audit](../../../Conformance/flat-plugins/NativePluginTypeTable.md).

## Reading the trace

Indexing the 595 compiled functions in the 33,145,782-byte Balabolka CreateInstall fixture allocated a median 1,684 MiB with two PowerShell pipelines per function. Collecting string literals and external calls in one loop over the decoded commands reduced that to 1,328 MiB. All ten serialized indices had the same hash. The medians exclude one warmup per implementation and cover four alternating pairs on PowerShell 7.6.10. In separate staged plugin runs, median allocation for a complete inspection fell from 2,941 to 2,578 MiB with identical result JSON. These are cumulative allocations and do not measure peak working sets.

The [install4j spool benchmark](install4j-spool/README.md) separates disk usage from live memory. The parser already decodes a solid archive to disk. Four requests for the same installer wrote four copies of that ZIP. A batch-scoped shared spool cut peak scratch space from 566 to 142 MiB; one request showed no material difference. This experiment does not enable shared spooling in production.

The [PowerShell and .NET retention audit](retention-audit/README.md) includes weak-reference controls for error history and pooled buffers. Check which object is still reachable before treating a high working set or a loaded assembly as a leak.

Plugin services can also outlive their runtime if a caller saves a read-only view of the injected services. Core now empties its backing dictionary after undo callbacks and scope disposal. The [lifecycle tests](../../../Core/Tests/PluginRetention.Tests.ps1) retain the view itself and check that the original injected object is collectible, including after activation rollback.

Each JSONL row records a pre-parse snapshot, a snapshot immediately after the parse function has returned and released its result and JSON text, and, on the `FullGc` route, a third snapshot after two full blocking collections with a finalizer wait between them. `Natural` never requests a collection. It is a separate run because collecting after each parse changes the next parse's heap state. The result root is observed through a weak reference in the full-GC route. An unrooted result does not rule out retained descendants.

`ManagedBytes` before a forced collection includes garbage that has not been collected yet. After full GC it approximates the live managed heap. `GcCommittedBytes`, heap size and fragmentation describe the last completed GC, whose index is also recorded. Private bytes and working set include the runtime, native or mapped allocations, and the harness itself. A growing working set or committed heap alone does not establish a leak. Compare the same fixture/order across passes and check live heap, assemblies and handles for sustained growth.

The child trace records its exit code, whether exit was observed, and both sampled memory maxima and Windows peak counters as of the last successful sample. A short-lived peak can be missed between polls. The host peak is lifetime high water and not a per-parse peak. Host and child peaks can occur at different times and should not be added. The harness does not observe the child's managed heap or force GC in the child.

`run.json` pins the fixture and stage files and records the runtime and sampling settings. The raw JSONL is written one row at a time, and `summary.json` excludes warmup from its aggregates. A failed parse stops the run after writing the failed row, so its errors do not contaminate later retention samples. Results are for these fixtures, options and pass counts. No thresholds are used as correctness assertions.
