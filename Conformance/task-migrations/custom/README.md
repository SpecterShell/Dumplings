# Custom task policies

Freeze the original task scripts before editing. The inventory groups scripts by the behavior at their check, including same-version rebuilds, release-history notifications, conditional submission and multi-package submission. A script can retain vendor-specific discovery even when its terminal policy is shared.

```powershell
$run = Join-Path $PWD "Sandbox/Evidence/custom-branches-$([guid]::NewGuid())"
./Conformance/task-migrations/custom/Get-BranchInventory.ps1 -SnapshotDirectory $run | Group-Object Behavior
```

Use `Get-DumplingsTaskUpdate -RecordCheck` where the task needs the check's status and logs before enrichment. Custom policies may deliberately write or submit a rollback, notify without writing, or change their submission target after writing. Keep those effects in order. `Send-DumplingsTaskMessage -FollowLog` preserves subsequent log updates to the same notification. Call the state and submission commands with the live context when later signer observations belong to the task's saved state.

| Behavior | What to compare |
| --- | --- |
| [Same-version rebuilds](../custom-single/README.md) | Ordering of the hash diagnostic, duplicate-PR override, write, URL changes, notification and submission. |
| [Release-history providers](../custom-history/README.md) | Whether the version is already in history when each predicate runs, including on rollback and forced first observation. |
| [Alternative status policies](../custom-actions/README.md) | Which combinations of new, changed, updated and rolled-back state trigger each effect. |
| [Guarded submissions](../custom-guarded/README.md) | Major-version gates, manual warnings, archive destinations and the effects already committed when a later step fails. |
| [Multiple destinations](../custom-fanout/README.md) | The package identifier, payload and notification session at each submission, including when one target fails. |
| [Year-based identities](../custom-year/Policy.ps1) | Which identifier owns the saved state and first notification, and which package name and identifier reach the dry manifest. |
| [Nonterminal checks](../custom-fallback/Replay.ps1) | Whether the script returns on version movement or continues into a second installer-version or hash check. |
| [Changed-only PR checks](#changed-only-pr-checks) | Which packages submit when only the URL changes, and whether the installer set is complete. |

## Changed-only PR checks

Archi, Cygwin and LLVM bypass the duplicate-PR check and submit when only installer URLs change. WinRAR also requires at least 15 installers. Lingma changes the configuration on a URL-only change but submits only on a version update. The fixtures exercise these differences without contacting the vendors. They run complete task scripts on fixed inputs and compare printed Markdown, persisted state, logs, queued messages and submission inputs. Two Cygwin cases also serialize and validate three manifest files each and compare their byte hashes.

```powershell
$suite = New-PesterContainer -Path ./Conformance/task-migrations/custom/ChangedOnly.Tests.ps1 -Data @{ BeforeRoot = "$run/before" }
Invoke-Pester -Container $suite
```

Without `BeforeRoot`, the suite runs the current scripts against fixed expectations. To produce a final per-file ledger, use the following command and keep it alongside the per-policy replay reports. An unchanged hash means the entire original file was preserved. A changed hash alone does not establish parity.

```powershell
./Conformance/task-migrations/custom/Compare-BranchInventory.ps1 -SnapshotDirectory $run | Export-Csv -NoTypeInformation -LiteralPath "$run/dispositions.csv"
```
