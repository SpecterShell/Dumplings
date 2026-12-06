# Incremental source-builder gate

[The validation and publication plan](../../../Dumplings-Plans/component-refactor/validation-and-publication.md#source-builder) calls for an incremental oracle before replacing the source builder. [The golden fixture](incremental.v1.json) keeps the original five phases and adds a same-version installer replacement. Metadata edits do not queue validation; changing the declared artifact hash at the same URL does. Queue digests cover the effective installer identity as compact, key-sorted UTF-8 JSON, separate from the artifact hashes in the synthetic YAML.

## C# planner

```powershell
dotnet run --project ./Conformance/source-builder/Planner.Conformance.csproj -c Release
```

The test calls the [planner library](../../Toolkits/source-builder/README.md) with [frozen normalized snapshots](normalized-snapshots.v1.json). It compares diff counts and queue targets, reasons and digests without using Rust, YAML or SQLite at runtime. The Rust replay below also checks those snapshot inputs against the actual staged working state.

## Rust staging replay

Run with PowerShell 7.4+, Pester, powershell-yaml, SQLite CLI, and a trusted local builder that supports the Rust v2 backend:

```powershell
$builder = (Resolve-Path ../winget-source-builder/target/release/winget-source-builder.exe).Path
$config = New-PesterConfiguration
$config.Run.Container = New-PesterContainer -Path @(
  './Conformance/source-builder/Incremental.Tests.ps1'
  './Conformance/source-builder/Recovery.Tests.ps1'
) -Data @{ BuilderPath = $builder }
$config.Run.PassThru = $true
$config.TestResult.Enabled = $false
$config.Output.Verbosity = 'Detailed'
Invoke-Pester -Configuration $config
```

The test skips without an explicit builder. It prints the executable hash and each phase result. It runs only local diff, build and inspection commands on copies in Pester's temporary drive. It checks SQLite integrity, the index's sidecar hash, exact staged version text, and byte reuse on a no-op. It never calls publish, downloads an installer, or registers a WinGet source.

The [recovery test](Recovery.Tests.ps1) stages a valid index, then submits a valid metadata edit alongside a malformed new manifest. The build must fail without changing the working package record, the validation queue, or any file in the good stage. After repair, the incremental build must include both changes, queue only the new installer, and produce an index that passes SQLite integrity and matches its sidecar hash.

These tests cover the staged v2 scan, diff and malformed-input recovery paths. They do not cover a killed process, failure during publication, v1, signing, hosted publication or WinGet client compatibility.
