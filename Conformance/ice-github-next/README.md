# GitHub Ice: alternate notes layouts

This batch covers direct GitHub release discovery with one of two notes layouts: a `zh-CN` notes URL before the body, or a `zh-CN` body before a separate `en-US` notes URL. Only the body goes through Ice. The task still selects the installer, sets the release date and writes the notes URL as before. Recovery uses the recorded numeric release ID and rejects responses for a different tag or ID.

| Task | GitHub tag | Release ID | WinGet reference version | Installer URLs |
| --- | --- | --- | --- | ---: |
| Cindy.Cindy | `v0.1.155` | 465760200 | 0.1.153 | 1 |
| Cindy.Cindy.CN | `v0.1.155` | 465760200 | 0.1.153 | 1 |
| czm15053.TrellisCard | `v0.2.6` | 390559410 | 0.2.6 | 1 |
| SuperGness.Codey | `v1.6.9` | 466070830 | 1.6.8 | 1 |
| DataElement.DSHDesktop | `v0.14.1` | 459242642 | 0.14.1 | 1 |
| mantougg.awem | `v0.1.2` | 425297752 | 0.1.2 | 1 |
| qingchencloud.cftunnel | `v0.8.1` | 291894566 | 0.8.1 | 2 |
| xiazhi88.Desic-Terminal | `v0.4.0` | 406023640 | 0.4.0 | 1 |

The scan found nine scripts with an exact matching notes block. `ccch1mneyyy.dsh-TUI` was excluded because it filters and sorts a release list, which this replay does not exercise. Partial bodies, filtered download or checksum sections, and installer-derived version mappings are outside this batch.

[Fixtures.jsonl](Fixtures.jsonl) records the exact tag response, ordered asset names and URLs, original script hash, log path, and installer selectors from the WinGet reference revision. The collector checks the repository, tag, version and asset URLs against the tracked log and verifies both the identifier and target locales in the local WinGet checkout. All 246 tracked logs for the eight tasks were checked for a notes URL without notes; none had that gap. The blank, wrong and late responses in the replay are simulated.

## Run

From the repository root, run the offline replay with frozen release metadata and a synthetic Markdown body:

```powershell
$cfg = New-PesterConfiguration
$cfg.Run.Path = './Conformance/ice-github-next/Replay.Tests.ps1'
$cfg.TestResult.Enabled = $false
Invoke-Pester -Configuration $cfg
```

To compare using the publisher bodies, collect them into a temporary file. This step makes seven read-only GitHub tag requests and needs a local `../winget-pkgs` checkout (or `-WingetRepo`). The collected fixture rows are emitted on stdout. Review any differences before replacing the frozen fixtures. The replay itself still runs offline and checks each body's normalized hash against the fixture.

```powershell
$capture = Join-Path ([IO.Path]::GetTempPath()) 'dumplings-ice-github-next-bodies.json'
./Conformance/ice-github-next/Collect.ps1 -BodyCapture $capture
$cfg = New-PesterConfiguration
$cfg.Run.Container = New-PesterContainer -Path ./Conformance/ice-github-next/Replay.Tests.ps1 -Data @{ BodyCapture = $capture }
$cfg.TestResult.Enabled = $false
Invoke-Pester -Configuration $cfg
```

Pass `PlanOnly = $true` in container data on the pre-migration checkout to test the proposed scripts before editing. Otherwise, the replay reads the migrated scripts and reconstructs the originals, which must match the frozen hashes. Both paths compare every emitted manifest, verify the selected installer URLs, and check that absent notes cannot carry forward. The late recovery check reloads disposable task data and invokes the real delivery function in dry mode. HTTP and installer downloads are mocked during replay; no installer is executed and no PR is created.
