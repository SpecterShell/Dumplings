# Additional retention in PowerShell parser hosts

This audit ran on Windows with PowerShell 7.6.10 and .NET 10.0.15 Workstation GC. Each variant used a fresh child process. It covers error history, pooled buffers, and assembly loading. It does not repeat the Inno type-table work. No installer or extracted program was executed.

## Error history can retain a disposed runspace

PowerShell records recent errors in the current runspace's [$Error list](https://github.com/PowerShell/PowerShell/blob/v7.6.10/src/System.Management.Automation/engine/ExecutionContext.cs#L818-L859), which keeps at most 256 entries on this version. [ThrowTerminatingError](https://github.com/PowerShell/PowerShell/blob/v7.6.10/src/System.Management.Automation/engine/MshCommandRuntime.cs#L2092-L2140) sets invocation metadata, and an [ErrorRecord can hold the original target](https://github.com/PowerShell/PowerShell/blob/v7.6.10/src/System.Management.Automation/engine/ErrorPackage.cs#L1017-L1037). [PowerShell #20458](https://github.com/PowerShell/PowerShell/issues/20458) is a related history-scope issue and does not report this retention mechanism.

Dumplings' [shared invoker](../../../../Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Invoke-IndependentInstallerCommand.ps1) runs the parser, propagates failures, and disposes both the pipeline and its private runspace. The [registry](../../../../Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Libraries/Infrastructure/InstallerFamilyRegistry.psm1#L213) turns inspection failures into an `Incomplete` diagnostic. Returning a string-only diagnostic does not remove the original record from history.

The synthetic decoder uses the stock invoker and registry with one shared type table. It allocates the same 256 KiB target on both successful and failing calls. The probe keeps only weak references to targets, private execution contexts, and runspaces. At 16, 64, and 280 failures, the host retained 16, 64, and 256 of each. For every surviving record, reflection followed `$global:Error -> ErrorRecord.InvocationInfo.MyCommand -> ScriptBlock.SessionStateInternal -> ExecutionContext` to the exact sampled private context. The context [references its current runspace](https://github.com/PowerShell/PowerShell/blob/v7.6.10/src/System.Management.Automation/engine/ExecutionContext.cs#L886-L896). Removing the history in the diagnostic host released every sampled target, context, and runspace. This proves the reference path and its effect without estimating exclusive retained size.

| Variant at 280 calls | Live targets / private runspaces | Post-GC managed MiB | GC committed MiB | Allocated since warmup, MiB |
| --- | ---: | ---: | ---: | ---: |
| Failing, history intact | 256 / 256 | 241.07 | 271.54 | 716.04 |
| Same host after history removal | 0 / 0 | 16.72 | 211.21 | 716.84 |
| Failing, history removed after each call | 0 / 0 | 16.49 | 40.88 | 715.77 |
| Successful | 0 / 0 | 16.39 | 40.77 | 653.15 |

The targets contain 64 MiB of byte arrays at the capped checkpoint (a subset of the full retained graph). Removing history barely changed cumulative allocation relative to the failing control, yet the objects died. The GC still reported 211.21 MiB committed immediately afterward. [.NET reports commitment separately from heap size and fragmentation](https://github.com/dotnet/runtime/blob/v10.0.15/src/libraries/System.Private.CoreLib/src/System/GCMemoryInfo.cs#L121-L171), so neither committed nor private bytes identify a GC root.

**Real Install4j control:** a SHA-pinned install4j 3.2.5 fixture failed eight static expansions under a one-byte limit. The host kept eight errors, but no observed private context or runspace survived full GC. Normal expansion of the same member kept no error records. One context and runspace survived its first post-series checkpoint and disappeared at the next. The real failure therefore did not reproduce the synthetic runspace root.

## Returned buffers stay in live worker slots

Toolkit [rents a 1 MiB buffer for XOR copies](../../../../Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Source/Managed/InstallerInfrastructure/BinaryIO.cs#L331), a path used by [Install4j](../../../../Modules/Dumplings.Plugins/Plugins/Installer.Install4j/Libraries/Installers/Install4j.psm1#L1969). The runtime [stores a returned array in a thread-static bucket](https://github.com/dotnet/runtime/blob/v10.0.15/src/libraries/System.Private.CoreLib/src/System/Buffers/SharedArrayPool.cs#L121-L165), uses shared partitions for displaced arrays, and [trims according to age and memory pressure](https://github.com/dotnet/runtime/blob/v10.0.15/src/libraries/System.Private.CoreLib/src/System/Buffers/SharedArrayPool.cs#L183-L288). See [.NET #58974](https://github.com/dotnet/runtime/issues/58974) for the runtime team's analysis of thread-local buffers and [.NET #52098](https://github.com/dotnet/runtime/issues/52098) for pool retention examples.

Four workers each called the production copy once, then 64 more times. The control copied the same bytes using a fresh array of the same size. The stream held only a weak reference to each worker's last array. Identity checks on the workers located all four pooled arrays in their exact `t_tlsBuckets` slots. All four survived while the workers were parked. None survived thread exit and full GC. No control array survived full GC.

| At the parked checkpoint | Surviving 1 MiB buffers | Post-GC managed MiB | GC committed MiB | Allocated, MiB |
| --- | ---: | ---: | ---: | ---: |
| Pooled production copy | 4 | 17.50 | 39.71 | 4.34 |
| Unpooled control | 0 | 13.48 | 50.87 | 260.47 |

This is bounded reuse for the tested worker and bucket count. The test does not estimate all buckets or shared partitions in a real workload. Removing the pool would lower the number of live buffers but substantially increase allocations.

## Process-wide caches

Toolkit [guards compilation by type identity](../../../../Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Libraries/Infrastructure/Runtime.psm1#L35). PowerShell [keeps a static source-assembly cache](https://github.com/PowerShell/PowerShell/blob/v7.6.10/src/Microsoft.PowerShell.Commands.Utility/commands/utility/AddType.cs#L660-L668) and [loads generated assemblies into the default load context](https://github.com/PowerShell/PowerShell/blob/v7.6.10/src/Microsoft.PowerShell.Commands.Utility/commands/utility/AddType.cs#L1168-L1198). The runtime [does not unload a non-collectible context](https://github.com/dotnet/runtime/blob/v10.0.15/src/libraries/System.Private.CoreLib/src/System/Runtime/Loader/AssemblyLoadContext.cs#L459-L471). The real loader left one matching assembly in that cache after 1, 8, and 32 disposed runspaces, all with the same module ID. Importing the same runtime without calling the loader left none. [PowerShell #21459](https://github.com/PowerShell/PowerShell/issues/21459) discusses host-wide caches and unload limits. [#25152](https://github.com/PowerShell/PowerShell/issues/25152) is a separate assembly-load failure report without evidence about repeated successful calls.

Core [invokes task scripts by path](../../../../Core/Libraries/TaskProviders.psm1#L122). This can populate PowerShell's [static cache keyed by script path and contents](https://github.com/PowerShell/PowerShell/blob/v7.6.10/src/System.Management.Automation/engine/runtime/CompiledScriptBlock.cs#L580-L636). An insertion clears the cache if its count already exceeds 1,024. The separate 4,200-task heap audit found 282 generated task paths in that rooted cache at its final checkpoint. [PowerShell #28122](https://github.com/PowerShell/PowerShell/issues/28122) discusses class identity after the cache clears. This audit did not repeat the task-cache experiment or test class reloads. [#20480](https://github.com/PowerShell/PowerShell/issues/20480) reports dynamic-script hosting growth unrelated to the repeated named-command invocation tested here.

## Invoker change rejected

The [boundary probe](Test-ErrorBoundary.ps1) compared the stock helper with three scratch-only changes. It checked mismatch, outer and inner error ID and category, diagnostic message, exception types, parameter binding, a synthetic cancellation, and the real Install4j limit failure. Every arm preserved a pre-existing caller history record. Every arm still retained all 12 synthetic private runspaces.

| Scratch variant | Result |
| --- | --- |
| Copy the error-stream record | No change. Every failure threw from `PowerShell.Invoke()` before the stream check; no failure returned a stream record. This includes Install4j. |
| Rewrap a caught record with its original exception | The checked contracts matched stock, but all 12 original synthetic errors were already in caller history when the catch block ran. Rewrapping could not release them. |
| Replace the caught exception with a new exception | The original errors were still in history. The synthetic inner ID/category were lost, argument binding changed from thrown to `Incomplete`, and Install4j's thrown exception type changed. |

Neither shared invoker changed. Install4j's tested failure did not retain a native runspace to release, and a PowerShell-level catch is too late for the synthetic path. The upstream [action-preference handler](https://github.com/PowerShell/PowerShell/blob/v7.6.10/src/System.Management.Automation/engine/runtime/Operations/MiscOps.cs#L1699-L1729) calls [error history recording](https://github.com/PowerShell/PowerShell/blob/v7.6.10/src/System.Management.Automation/engine/runtime/Operations/MiscOps.cs#L2019-L2027) before it processes the action preference. If a real workload exhibits the original-record root, the next experiment should intercept that specific failure before the host binder sees it, for example in a managed invocation shim. It would need to preserve typed binding and termination exceptions, and compare outer and inner error metadata against the stock route. Do not clear caller history or rewrite every exception at the boundary.

Run the boundary probe once per variant in a fresh process. The saved comparison is in `Sandbox/Evidence/parser-memory-retention-audit/boundary-final-v2/comparison.json`.

```powershell
$audit = './Utilities/Testing/parser-memory/retention-audit'
$out = './Sandbox/Evidence/parser-memory-retention-audit/boundary-replay'
foreach ($variant in 'Stock', 'CopyStreamRecord', 'CopyThrownRecord', 'ReplaceThrownException') {
  pwsh -NoProfile -File "$audit/Test-ErrorBoundary.ps1" -Variant $variant -OutputDirectory "$out/$variant"
  if ($LASTEXITCODE) { throw "Boundary variant $variant failed" }
}
```

## Reproduce

Run from the repository root, with a fresh output directory and a new PowerShell process for each arm. The Install4j arms build a temporary stage and require the pinned offline fixture. The only staged invoker change observes private runspaces at open. The other arms require no external fixtures.

```powershell
$audit = './Utilities/Testing/parser-memory/retention-audit'
$out = './Sandbox/Evidence/parser-memory-retention-audit/replay'
foreach ($mode in 'ErrorHistory', 'PrunedHistory', 'Success', 'Pool', 'Unpooled', 'Install4jLimit', 'Install4jSuccess') {
  pwsh -NoProfile -File "$audit/Measure-Retention.ps1" -Mode $mode -OutputDirectory "$out/$mode"
  if ($LASTEXITCODE) { throw "Audit arm $mode failed" }
}
foreach ($mode in 'ManagedInfrastructure', 'ImportOnly') {
  pwsh -NoProfile -File "$audit/Measure-AssemblyCache.ps1" -Mode $mode -OutputDirectory "$out/$mode"
  if ($LASTEXITCODE) { throw "Audit arm $mode failed" }
}
```

The saved local runs are under `Sandbox/Evidence/parser-memory-retention-audit/final` and `assembly-2`. The main probe saves counts, source hashes, and heap, commit, working set, private bytes, and allocation readings. It takes a natural snapshot before each checkpoint's forced GC. It does not provide an uninterrupted natural-GC profile. The collector calls and history removal are diagnostic controls and are not production recommendations.
