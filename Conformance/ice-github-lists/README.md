# GitHub Ice: release lists and filtered notes

Six tasks keep their existing GitHub list selection and use the shared Ice handler for release notes. OSW keeps its existing `Downloads` section filter in a task-local handler. All seven pin recovery to the discovered release ID and tag. Installer selection, release dates and notes URLs stay in the normal task path.

| Task | Selected tag | Release ID | Discovery | Installer URLs |
| --- | --- | ---: | --- | ---: |
| ccch1mneyyy.dsh-TUI | `v0.20.2` | 450877496 | Highest stable version in list | 1 |
| Okazaki-Yumemi.YMarkdownG | `v0.6.3` | 440110736 | Highest stable version in list | 1 |
| chezhe.Aleph | `v0.7.1` | 96616184 | First list entry (prerelease) | 1 |
| EYHN.SpaceThumbnails | `v1.0.1` | 65299900 | First list entry (prerelease) | 1 |
| IsHexx.ToDoReminder | `v1.2.0` | 372779154 | First list entry | 1 |
| tp7.Sushi | `0.5.1` | 6126759 | First list entry (prerelease) | 1 |
| yinxulai.OSW | `v1.3.3` | 430441944 | Latest for discovery only | 2 |

[Fixtures.jsonl](Fixtures.jsonl) freezes the order, tag and flags of every list entry and all assets of the selected releases. Each selection matches the tracked task log and its exact-version WinGet reference. OSW's pinned release has human notes and a separate `Downloads` section. All 26 tracked logs for the migrated tasks already had notes. Late and wrong responses in the replay are simulated.

Posit Ark matched the list shape but was excluded: all 67 tracked logs had a notes URL without notes, and all 30 bodies in the captured response were blank. The selected pattern also excludes dantmnf.MHC2Gen (moving `ci-build` tag and date-plus-ID version), hongfeiyucode.DeepSeekHarnessDesktop (different version projection), and AIDotNet.NextCoWork (the script and tracked notes URL name different repositories). Those cases need their own evidence and are not covered by this replay.

## Offline replay

```powershell
$cfg = New-PesterConfiguration
$cfg.Run.Path = './Conformance/ice-github-lists/Replay.Tests.ps1'
$cfg.TestResult.Enabled = $false
Invoke-Pester -Configuration $cfg
```

The replay checks every emitted manifest, installer projection, both notes locales and absence of inherited notes. It reloads pending metadata from disposable task data, rejects wrong releases and checks that a late body returns `DryRun` without changing the saved state. The sorted-list cases include a higher prerelease that must be ignored. The OSW case checks that nested download content is removed while notes after it survive. All HTTP and installer downloads are mocked.

## Publisher bodies

To repeat the comparison with publisher bodies, capture GitHub responses in a temporary directory using the authenticated GitHub CLI. These are read-only requests. The collector prints the projected fixture rows; review changes before updating the frozen fixture. The replay checks the body hashes against the frozen rows. Use the matching local `../winget-pkgs` checkout or pass `-WingetRepo`.

```powershell
$sources = Join-Path ([IO.Path]::GetTempPath()) 'dumplings-ice-release-list-sources'
./Conformance/ice-github-lists/Collect.ps1 -SourceDirectory $sources -Refresh
$cfg = New-PesterConfiguration
$cfg.Run.Container = New-PesterContainer -Path ./Conformance/ice-github-lists/Replay.Tests.ps1 -Data @{ SourceDirectory = $sources }
$cfg.TestResult.Enabled = $false
Invoke-Pester -Configuration $cfg
```

Use `PlanOnly = $true` in container data on the pre-migration task scripts and configs, with the proposed OSW handler available in its task directory. The normal command replays the migrated files and verifies the reconstructed originals against their frozen script hashes.
