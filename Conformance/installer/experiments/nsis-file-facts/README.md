# NSIS immutable file facts

This experiment replaces null-content virtual file records with sealed C# facts in a disposable NSIS stage. Branches still clone the filesystem dictionary. They share the immutable fact values and copy content-bearing records as before. No shipped parser source is modified.

Run from the repository root on Windows with PowerShell 7.4 or later. Use a new evidence directory and export the corrected checkout before applying the candidate patch. The selected fixtures must already be cached.

```powershell
$experiment = './Conformance/installer/experiments/nsis-file-facts'
$evidence = './Sandbox/Evidence/nsis-native-experiments/file-facts'
$run = (New-Item -ItemType Directory -Path "$evidence/retest-01").FullName
$baseline = Join-Path $run 'baseline'
$candidate = Join-Path $run 'candidate'
$null = ./Utilities/Testing/New-DumplingsPluginStage.ps1 -Plugin Installer.NSIS.InProcess -Destination $baseline
Copy-Item -LiteralPath $baseline -Destination $candidate -Recurse
& "$experiment/Update-FileFactsStage.ps1" -Stage $candidate
pwsh -NoProfile -NonInteractive -File "$experiment/Test-FileFacts.ps1" -Stage $candidate
& "$experiment/Measure-FileFacts.ps1" -Run $run -Rounds 2
```

The runner records the exact staged source hashes, fixture hashes, and options in `run.json`. It runs BongoCat with x64, DBeaver with no options, and Tencent with x64 and an explicitly empty, complete filesystem. Each pair uses fresh PowerShell processes, and the second pair reverses the order. The shared performance mutex excludes cooperating benchmarks, not unrelated host work. Only parser inspection runs. Installers and payloads are never executed.

`samples.csv` records parse allocations, process CPU, lifetime peak private commit and working set before JSON serialization. Full JSON comparison against the corrected baseline includes diagnostics and array order, but ignores object key order. Pass `-BeforeFix` with a before-fix export in the common layout to compare its full JSON once per fixture. Use that measurement for context, not to estimate the file-facts effect.

Treat the pairs as a screen for consistent effects, not a significance test. A credible regression on the non-branching fixture blocks shipping. Negligible or uncertain differences need discussion before any production change.

## Corrected source retest

The two pairs in `retest-01` all matched the corrected baseline's full inspection JSON. Means are shown below as corrected baseline to corrected candidate.

| Fixture | Managed allocation (GiB) | Peak private commit (MiB) | Process CPU (s) |
| --- | ---: | ---: | ---: |
| BongoCat x64 | 1.60 to 1.57 | 179.66 to 181.04 | 9.09 to 10.45 |
| DBeaver unscoped | 5.24 to 4.14 | 295.95 to 219.13 | 24.30 to 22.23 |
| Tencent fresh x64 | 2.85 to 2.84 | 214.62 to 207.45 | 18.20 to 17.30 |

The before-fix measurements used the same options and ran once per fixture. Before-fix BongoCat JSON matched. DBeaver and Tencent JSON differed from the corrected baseline, so their before-fix samples do not estimate the file-facts effect. Tencent's earlier allocation and CPU increases did not reproduce in the two corrected pairs.

To repeat only the control, copy the corrected `baseline` and `candidate` stages into a new run directory and pass `-Fixture bongocat -Rounds 4`. `retest-bongocat-02/stage-sha256.json` fingerprints every file in both copied stages. Keep both exports and that manifest if adopting the candidate. After adoption, the experiment should accept fingerprint-verified prepared stages rather than asking the new checkout to reproduce the pre-adoption baseline.

## BongoCat follow-up

Four additional pairs used the same stages under the shared performance mutex. All eight inspections matched the corrected baseline. Positive values mean the candidate used more time or memory.

| First in pair | CPU | Parse wall time | Managed allocation | Peak private commit |
| --- | ---: | ---: | ---: | ---: |
| Baseline | -7.84% | -10.13% | -1.51% | +0.48% |
| Candidate | +14.93% | +9.29% | -1.68% | -0.46% |
| Baseline | +2.69% | -0.82% | -1.71% | -0.08% |
| Candidate | +16.10% | +11.14% | -1.65% | +2.78% |

**Decision: do not adopt.** The median paired CPU increase was 8.81%; CPU rose in five of six corrected BongoCat pairs across both runs. The strongest follow-up losses occurred when the candidate ran first, so the data do not establish how much of the difference comes from order rather than the implementation. They also do not clear the regression concern. DBeaver's savings and the absence of the earlier Tencent regression are worth retaining as evidence, but do not justify changing the default on this control.
