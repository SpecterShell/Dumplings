# GitHub Ice: quoted discovery URLs

This batch covers tasks that pass a double-quoted `/releases/latest` URL to GitHub, derive the version with `-replace '^v'`, and select installers from literal asset-name filters. Discovery stays as it was. Only the release notes enter Ice, and retries use the captured release ID and tag.

| Task | Tag | Installer URLs |
| --- | --- | ---: |
| EMQ.MQTTX | `v1.13.3` | 2 |
| ghost-him.ZeroLaunch-rs | `v1.5.9` | 2 |
| Hunlongyu.ZYPlayer | `v2.8.8` | 2 |
| OleguerLlopart.OpenComic | `v2.0.0` | 2 |
| Runebook.Tome | `0.13.0` | 1 |
| sigoden.Dufs | `v0.47.0` | 2 |
| TailwindLabs.TailwindCSS | `v4.3.5` | 1 |

The collector checks the exact GitHub tag against a tracked task log and replays each original asset filter against the full ordered asset array. [Fixtures.jsonl](Fixtures.jsonl) records that array, the original script and body hashes, and the WinGet reference selectors. Publisher bodies stay in the temporary capture directory.

Of 63 matching legacy notes blocks, 17 had the supported discovery and installer shape. Seven passed. [Census.json](Census.json) records the first blocker for the other 56: 46 out-of-shape tasks, five mismatches between history and the current task, four missing or mismatched WinGet references, and one exact release with an empty publisher body. Mobsya ThymioSuite failed the baseline dry run because both task entries use `x64` but WinGet also requires `x86`; its installer mapping needs separate work.

## Replay

```powershell
$cfg = New-PesterConfiguration
$cfg.Run.Path = './Conformance/ice-github-quoted/Replay.Tests.ps1'
$cfg.TestResult.Enabled = $false
Invoke-Pester -Configuration $cfg
```

The offline run uses the frozen assets and a synthetic body. It compares every dry manifest on complete and blank notes, checks that notes are not inherited, and verifies that only the pinned release can deliver late notes in dry mode. The test runs against a disposable WinGet repo with mocked downloads and HTTP.

To repeat with captured publisher bodies, use the following commands from the repository root. The collector fetches missing exact-tag responses with read-only GitHub CLI requests. It requires a local `../winget-pkgs` checkout or `-WingetRepo`. Use a new capture directory to refresh the evidence rather than replacing the frozen files.

```powershell
$sources = Join-Path ([IO.Path]::GetTempPath()) 'dumplings-ice-github-quoted-sources'
$tasks = Get-Content ./Conformance/ice-github-quoted/Fixtures.jsonl | ConvertFrom-Json | ForEach-Object Task
./Conformance/ice-github-quoted/Collect.ps1 -SourceDirectory $sources -Task $tasks -FetchMissing
$cfg = New-PesterConfiguration
$cfg.Run.Container = New-PesterContainer -Path ./Conformance/ice-github-quoted/Replay.Tests.ps1 -Data @{ SourceDirectory = $sources }
$cfg.TestResult.Enabled = $false
Invoke-Pester -Configuration $cfg
```

Set `PlanOnly = $true` in the container data on the pre-migration checkout. In normal mode the replay reads the migrated files and checks the reconstructed originals against the frozen script hashes.
