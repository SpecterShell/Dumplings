# Eigent GitHub Ice replay

The [November 17, 2026 snapshot](../../../Tasks/Eigent.Eigent/Log_20261117T140831Z.yaml) records Eigent `1.0.8` with its installer, publication time and release URL, but no `ReleaseNotes`. The preceding [1.0.7 snapshot](../../../Tasks/Eigent.Eigent/Log_20261030T140758Z.yaml) and the following [1.0.9 snapshot](../../../Tasks/Eigent.Eigent/Log_20261201T001246Z.yaml) both record notes. The publisher's [v1.0.8 release](https://github.com/eigent-ai/eigent/releases/tag/v1.0.8) now has a changelog covering navigation, search and the conversation timeline. The snapshot shows that Dumplings missed those notes, but it does not show when the publisher added them.

The handler reuses the discovery response and, if notes are missing, retries the saved tag through GitHub's [get release by tag endpoint](https://docs.github.com/en/rest/releases/releases#get-a-release-by-tag-name). The release bodies for [v1.0.6](https://github.com/eigent-ai/eigent/releases/tag/v1.0.6), [v1.0.7](https://github.com/eigent-ai/eigent/releases/tag/v1.0.7), [v1.0.8](https://github.com/eigent-ai/eigent/releases/tag/v1.0.8) and [v1.0.9](https://github.com/eigent-ai/eigent/releases/tag/v1.0.9) contain human notes rather than download or checksum tables. The handler keeps the existing Markdown conversion. This migration does not backfill older snapshots.

The offline tests run the real task, before-task hook and dry submission with mocked GitHub responses and synthetic installer bytes. The reference manifest contains older notes. The tests check that a missing body clears those notes from the new dry manifest, a late body is delivered only to the saved version, and a wrong tag or version cannot supply notes. Complete releases produce no pending work and are not resubmitted on unchanged polls.

```powershell
$config = New-PesterConfiguration
$config.Run.Path = './Conformance/task-migrations/ice-github/Replay.Tests.ps1'
$config.TestResult.Enabled = $false
Invoke-Pester -Configuration $config
```
