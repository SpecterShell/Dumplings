# Parser parity on pinned fixtures

Run from the Dumplings root on Windows with PowerShell 7.4 or later and the local fixture depot. The harness verifies the lengths and SHA-256 values in the [fixture catalog](../Data/fixture-catalog.csv) before invoking a parser.

```powershell
./Utilities/Testing/http-range/Measure-InstallerRangeParity.ps1 -Case MSIX,MSI -Loopback -OutputDirectory ./Sandbox/Evidence/range-parity
```

Pass `-BaselineStage` and `-CandidateStage` to compare trusted flat installations. When omitted, the harness stages the current checkout and uses the same stage in separate PowerShell processes. A candidate needs the standalone family recipe for each selected case, plus `Installer.MSI` for partial MSI checks and `WinGet.Download` for loopback. The baseline does not need the partial readers.

MSIX compares the complete outer manifest, manifest path and signature-part hash. Standalone MSI compares its base identity and `ALLUSERS` properties with full inspection. The Wise cases compare the selected nested MSI's identity, length and SHA-256, then try the partial reader on the extracted MSI. These cases do not claim a partial read of the outer Wise executable. The harness fails after writing the report if a required comparison fails or the partial reader returns incomplete evidence. Nothing executes an installer or payload.

`-Loopback` uses `New-WinGetHttpRangeStream` against the existing byte-range fixture server. The report distinguishes HTTP request counts and response-body bytes from logical parser reads and estimated 64 KiB page coverage. Loopback contacts no publishers. A trusted `-RangeStreamFactory` script can supply another seekable stream for MSI and MSIX. `-Replay` instead opts into the separate [publisher byte replay](README.md).

The output includes fixture and module hashes, both full inspection results, timings and `summary.json`. Comparison ignores JSON object key order but preserves array order and value types. Timing excludes the probe, hashing and JSON serialization. The first inspection has already had a probe in the same process.
