# Tracked task migration replay

`Batches.psd1` lists the 45 remaining historical callers of `CheckInstallerUpdates`. The earlier `ABC.PowerExtension` migration has its own replay one directory up.

| Batch | Scripts | What the script does |
| --- | ---: | --- |
| Direct | 11 | Reads the installer version and completes the check. |
| Discovery | 18 | Resolves the installer from a page, redirect or provider, or reads the version from a nested file. |
| Metadata | 13 | Enriches the checked candidate with release metadata. Some helpers take the candidate as a parameter; two also read the retained download. |
| Prefetch | 2 | Reads an archive before checking so the discovered installer entry names the correct member. |
| Outside this batch | 1 | Fortinet.FortiClientVPN enriches the checked candidate from a nested MSI before completion. This fixture set has no pinned FCP image table or matching FIMG/MSI for an end-to-end replay. |

Run the suite from the repository root with PowerShell 7.4 or later, Pester, the project's normal PowerShell dependencies and 7z on PATH:

```powershell
Invoke-Pester ./Conformance/task-migrations/tracked-batches/Replay.Tests.ps1
```

To retain the observed records for a particular batch:

```powershell
$dir = Join-Path $PWD "Sandbox/Evidence/tracked-batches/$([guid]::NewGuid())"
$container = New-PesterContainer -Path ./Conformance/task-migrations/tracked-batches/Replay.Tests.ps1 -Data @{ Batch = 'Metadata'; EvidencePath = $dir }
Invoke-Pester -Container $container
```

The suite reads legacy scripts, task config and historical state from the Git revision in the inventory. It runs each legacy script and the corresponding working-tree script on the same PackageModule runtime. Both get the same source responses, installer bytes and synthetic local reference manifests. Real tracking, hashing, archive extraction, metadata enrichment, state persistence and dry manifest generation run. Binary version readers and signer observations use fixtures. The queue captures rendered messages without sending them.

Every migrated task covers first observation, an unforced version increase, a forced release from historical state, unchanged inputs and a same-version rebuild. Where the validator permits it, another run changes only the server's header: it must write tracking evidence without printing, messaging or submitting. Byte length and SHA256 cannot change independently of the bytes in these fixtures. The suite also requires successful release-note extraction in the metadata batch.

Each pair compares task state, status, logs, printed output, probe/download and effect order, queued payloads, persisted YAML data and the SHA256 of every generated manifest file. Temporary-file assertions run after disposal. For ABUS.ABUSKeyManager and H-BAU.FERBOXDesign the legacy task leaves its own predownload in the cache; the command path removes it. Both paths must agree on release output. No installer or extracted executable runs.

The migration run matched 257 old/new records: five cases for each of the 44 scripts and 37 evidence-only cases. Across 132 paired dry submissions, all 792 manifest file hashes matched.

These checks establish migration equivalence on the fixture inputs. They don't verify live vendor endpoints, authentic publisher signatures, actual installer versions or the current upstream WinGet manifests. Rollback handling is covered separately for the pilot task, not repeated for each package here.
