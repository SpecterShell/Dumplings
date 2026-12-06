# Managed parser heap snapshots

Build the inspector with .NET 10 and an already cached `Microsoft.Diagnostics.Runtime` package. The third argument is a fresh JSON output path. Pass the DAC (`mscordaccore.dll`) from the exact PowerShell installation running the target.

```powershell
$artifacts = Join-Path $PWD Sandbox/Evidence/parser-heap-build
dotnet build ./Utilities/Testing/parser-memory/heap/ParserMemoryHeap.csproj -c Release `
  --artifacts-path $artifacts --source "$HOME/.nuget/packages" -p:NuGetAudit=false
dotnet (Join-Path $artifacts 'bin/ParserMemoryHeap/release/ParserMemoryHeap.dll') `
  $ChildPid (Join-Path $PSHOME 'mscordaccore.dll') $SnapshotPath
```

Run this against a diagnostic child at a known checkpoint. The inspector briefly suspends the process, walks its managed heap and releases it when it exits. It does not force GC or read installer files. Take equivalent checkpoints if comparing snapshots; to measure survival separately from allocation, request a full collection in the child before each checkpoint.

`Types` counts all objects reached from enumerated CLR roots. `RootKinds` and `StaticOwners` describe the first shortest path assigned to each object. The tool resolves GC static field names for PowerShell, CoreLib and the DLR assemblies; other owners may appear only as CLR root kinds. `Paths` gives one field-by-field example per reported type and owner group and marks paths that traverse a dependent handle. The examples and group sizes do not prove that the root path is unique or that removing that reference would reclaim every object in its group. Weak references are not treated as roots.
