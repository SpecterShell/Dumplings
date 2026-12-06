# NSIS simulation experiments

These experiments statically inspect cached installers or replay events from those inspections. They use disposable plugin exports and do not change the shipped parser. Run them from the repository root on Windows with PowerShell 7.4 or later. Build and evidence outputs belong under `Sandbox/Evidence`.

## Replay the same branches

[Capture-Trace.ps1](nsis-replay/Capture-Trace.ps1) records forks, registry value writes and deletions, and merges from the running simulator. Key and value IDs in the trace preserve the source data via separate symbol tables. Each capture compares the complete instrumented parser output against an uninstrumented run, then checks the map at every merge and at completion against the original simulator. The trace preserves observed execution order. It does not implement opcode dispatch, localization, the virtual filesystem, or the rest of NSIS.

The [C#](nsis-replay/csharp/README.md) and [Rust](nsis-replay/rust/main.rs) executables implement the same two algorithms. Eager mode clones a flat map at every fork. Shared mode records each branch's changes separately until a fork needs a new snapshot. A deletion is an explicit override. In both modes a merge retains a key only if every participating branch has the same value. Each engine writes sorted merge and final results, which the driver checks against a third implementation in PowerShell before accepting a timing.

```powershell
$lab = Join-Path $PWD 'Sandbox/Evidence/nsis-native-experiments'
$exp = Join-Path $PWD 'Conformance/installer/experiments/nsis-replay'
$build = Join-Path $lab 'build'
$project = Join-Path $exp 'csharp/NsisReplay.csproj'
dotnet publish $project -c Release --artifacts-path "$build/csharp/il-obj" -o "$build/csharp/il"
dotnet publish $project -c Release -r win-x64 --self-contained false -p:PublishReadyToRun=true --artifacts-path "$build/csharp/r2r-obj" -o "$build/csharp/r2r"
dotnet publish $project -c Release -r win-x64 -p:PublishAot=true --artifacts-path "$build/csharp/aot-obj" -o "$build/csharp/aot"
rustc --edition=2024 -C opt-level=3 "$exp/rust/main.rs" -o "$build/nsis-replay-rust.exe"
& "$exp/Capture-Trace.ps1" -RunName comparison
& "$exp/Invoke-ReplayMatrix.ps1" -Capture "$lab/traces/comparison" -Build $build -Destination "$lab/replay-comparison"
```

The matrix runs each design once per cold child, then repeats the trace 2,000 times per process to measure the kernel above timer noise. Each configuration uses three fresh-process rounds and rotates the run order. In the two-child configuration, the parent samples the sum of current private bytes and working sets approximately every 5 ms until both children report. This is a sampled lower bound. A working-set sum can count shared pages twice. Individual process peaks use Windows high-water counters. The reported kernel time excludes file I/O and canonical output; batch time includes startup and output. No time threshold determines correctness.

The [synthetic control](nsis-replay/New-ReplayControl.ps1) starts with 2,048 values and forks 16 ways. Use it to see what happens when a large common prefix dominates the workload. Use the captured traces to decide whether this happens in a real installer.

## Measure the full parser

Use the [heap checkpoints](nsis-heap/README.md) to investigate objects still reachable at forks and merges. Heap collection perturbs the process. Use separate, uninstrumented processes for elapsed time and peak memory comparisons. The [prebuild experiment](nsis-prebuild/README.md) compares the same helper source loaded by `Add-Type` or from a Release assembly, including one caller-plus-worker measurement. The [integration experiment](nsis-integration/Measure-Integration.ps1) substitutes one registry evidence operation in the full parser. The [registry fork experiment](nsis-registry-cow/README.md) tests sharing nested registry tables. The [file facts experiment](nsis-file-facts/Measure-FileFacts.ps1) shares immutable virtual files while keeping writable file content isolated. None of these latency measurements represent a complete Rust or C# interpreter.

The [output-directory experiment](nsis-paths/Measure-Paths.ps1) tests a semantic correction discovered during profiling. Its expected difference is the projected file paths. Compare those to independent archive evidence and check the remaining public fields separately. See the [measured results](../../../../Dumplings-Plans/component-refactor/nsis-simulation-experiments.md).
