# Installer family performance sweep

Run from the Dumplings root in PowerShell 7.4 or later:

```powershell
./Utilities/Testing/performance/Measure-InstallerFamilies.ps1 -OutputDirectory ./Sandbox/Evidence/installer-profile
```

The sweep reads the trusted family descriptors referenced by the current stage recipes and also lists host-only recipes and descriptors without a usable recipe. It uses the registered in-process `Inspect` callback for each enabled family. Advanced Installer uses the registered `installer.msi` service and includes the registry probe because its Inspect callback reads the probe context. The summary labels that exception. Host-only and JSON-worker routes are inventoried but not timed. That keeps the allocation and heap counters in the process that does the parsing.

Fixtures must already exist in the durable depot. The default is the sibling `Dumplings-TestFixtures` directory, or `DUMPLINGS_TEST_FIXTURE_ROOT` if set. Override it with `-FixtureRoot`. The [fixture pins](InstallerFixturePins.psd1) come from the repository fixture tests, the native type-table audit, and local fixture sidecars. The runner verifies the SHA-256 before inspection. It does not download, launch, or explicitly expand an installer. Some adapters inspect archive members or nested installer metadata internally.

One worker runs at a time by default. Each attempt gets its own process and a 120-second budget including staging. Discovery, stage, and import failures get one delayed retry at the end of the queue so the other families can proceed. Rerun an individual family into a fresh output directory with `-Family MSI` or a comma-separated list. Use `-TimeoutSeconds` to investigate a timed-out case and `-ThrottleLimit 2` only when comparing isn't sensitive to overlapping processes.

Cold time and allocation describe the first Inspect call after family registration (excluding PowerShell startup). The report records registration separately. The warm measurements do not force collection or serialize the result. After the last call releases its result, two blocking collections and a finalizer wait precede the post-GC snapshot. The managed counter includes the loaded PowerShell host and adapter. It is not a leak test. Cumulative allocation is separate from working set, private bytes, and retained heap. The lifetime peak includes import and warmup. Peer shell CPU counts only other PowerShell and .NET processes present at both timing boundaries and does not prove that the machine was idle.

For a comparison, point a single-family run at a trusted frozen export with `-StagePath`. The worker copies the stage without modifying the original. Use `-CaptureResult` to save full metadata from a separate call after the memory snapshot. Compare `stage-hashes.csv` and `metadata.json` across runs.

`run.json` records discovery and settings; `summary.csv` is the aggregate. Each attempt keeps the result or failure phase, stderr, stage file hashes and raw observations. No timing thresholds are used as tests. Compare families as individual fixture workloads without treating them as normalized parser rankings.
