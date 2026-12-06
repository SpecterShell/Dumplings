# Installer oracle replay

Run from the Dumplings root on Windows with PowerShell 7.4+, Pester 5.8+, and initialized Core and Dumplings.Plugins checkouts:

```powershell
$result = Invoke-Pester ./Conformance/installer -Output Detailed -PassThru
if ($result.Result -ne 'Passed') { throw "Installer oracle: $($result.Result)" }
```

[cases.v1.json](cases.v1.json) records static results for exact bytes. Each fixture has an ordered list of operations. An `expected` object lists required fields: a null must be present, an empty array must be empty, and unlisted fields are outside the check. Both successful Cjwdev selections must also match `selectedMsiIdentity` and the length and SHA-256 of their extracted MSI. The ARM64 case expects a selection error, not an ARM64 package.

The runner reads the sibling `Dumplings-TestFixtures` cache or the directory named by `DUMPLINGS_TEST_FIXTURE_ROOT`. Source URLs document provenance and are never requested. A missing artifact skips its checks by name. A length or SHA-256 mismatch fails before parsing. The synthetic probe needs no cache. Pester owns the extracted files; no installer or payload runs. Automatic detection omits Authenticode trust lookup so it can run offline.

The runner selects NSIS, Advanced Installer, and its MSI service in a Core row preset. It checks the same cases through the public commands and the family registry. In plugin mode, `auto.detect` calls automatic `Inspect` because the expected fields include metadata. Named `Detect` returns probe evidence even for the marker-only mismatch. Selected MSI and `Expand` calls use the same architecture, identity, error and file checks as the public commands.

To run just the plugin target:

```powershell
$container = New-PesterContainer -Path ./Conformance/installer/InstallerOracle.Tests.ps1 -Data @{ Mode = 'Plugin' }
Invoke-Pester -Container $container -Output Detailed
```

## Benchmark real inspections

Run [Measure-InstallerInspection.ps1](../flat-plugins/Measure-InstallerInspection.ps1) on the [14-file corpus](inspection-corpus.txt) to compare preset activation with direct family import for NSIS, Inno and Advanced Installer:

```powershell
./Conformance/flat-plugins/Measure-InstallerInspection.ps1 -OutputDirectory "./Sandbox/Evidence/inspection-$(Get-Date -Format yyyyMMdd-HHmmss)"
```

Use `-RelativePath` to select a subset of pinned cache paths. The harness verifies every SHA-256 before staging, then creates a fresh PowerShell host for each file and backend. It measures import separately from the first and repeated named `Inspect` calls. Each call includes the structural probe. Repeated calls reuse the host and keep each operation's private runspace. This measures the registry API; the task manifest updater has its own call path and result cache.

Each run writes one JSONL measurement per pair and retains both full inspection results in numbered directories. The command fails on incomplete or mismatched results. Both routes measure CPU, managed allocation and process high-water. The high-water mark covers the process lifetime, including imports and earlier verification. Timing thresholds are intentionally outside the conformance tests.

For NSIS heap checkpoints, prebuilt helpers and equivalent C#/Rust branch replays, see the [simulation experiments](experiments/README.md).
