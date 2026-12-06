# Task decision replays

Run from the Dumplings root with PowerShell 7.4+, Pester and the repository's PowerShell dependencies installed:

```powershell
$run = Invoke-Pester ./Conformance/task-decisions -Output Detailed -PassThru
if ($run.Result -ne 'Passed') { throw 'Task decision replay failed.' }
```

The two v1 JSON files describe independent cases. Their authority is the legacy implementation recorded in the [baseline inventory](../../Utilities/Testing/Data/baseline.json), including the working-tree versions of `PackageTask.ps1` and `InstallerTracking.psm1`. The historical class now lives in [PackageModule test support](../../Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels/) and is loaded explicitly by the oracle. The releases, prior states and installer bytes are synthetic. Each test copies the named task script into Pester's temporary directory and constructs a fresh task there. A null `last` means no state file exists.

## Reading the expectations

In [ordinary.v1.json](ordinary.v1.json), every switch case receives the same GitHub release. A prior `version` and ordered `urls` stand for the prior state's `Version` and `Installer[].InstallerUrl`. The status string is the literal return from one `Check()`. Splitting a nonempty string on `|` gives the ordered status flags. An empty string means no flags. The replay runs Prism's switch, including its overlapping regex clauses. It checks whether release metadata was present at print time and compares source-identity warnings separately from release-note logging. The validation cases pass malformed candidates straight to `Check()`.

In [tracked.v1.json](tracked.v1.json), a named `last` refers to the state object of that name in the same file. ABC receives its usual GET/ETag options with a fixed user agent. The probe returns `probeETag` if present, otherwise `etag`. The download returns `etag` and the UTF-8 bytes of `body` without a BOM or newline. The test reader takes the version before the colon. The legacy tracker hashes the local file. The baseline already contains the request and reader identities for this setup. No preceding case needs to run to build that baseline.

`effects` lists method calls in order, before runner permission gates. A repeated entry counts as another call. The tracked flags `NeedsMetadata`, `ShouldWrite`, `ShouldMessage` and `ShouldSubmit` correspond to the presence of `Print`, `Write`, `Message` and `Submit` respectively. The replay checks the flags **and** observes the calls. It also compares the ordered probe/download/reader trace (`io`) and the candidate's validator history (`acceptedValues`). On rollback, that history describes the rejected candidate, not persisted state.

## Parity boundary

The oracle tests exercise the historical task methods. The command tests exercise the provider contexts against the same decisions. Local fixtures stand in for GitHub, installer downloads, and version extraction. The tests record publishing effects without running an installer, sending a message, or submitting a manifest. ABC's real URL is part of its persisted request identity and is never contacted.

The legacy replay uses frozen scripts from [task-migrations/legacy](../task-migrations/legacy/). [TaskUpdate.Tests.ps1](TaskUpdate.Tests.ps1) replays the same observations through `Get-DumplingsTaskUpdate` without publishing. [TaskCompletion.Tests.ps1](TaskCompletion.Tests.ps1) completes each decision and checks the actions in order, including failures and repeated completion. [ExplicitEffects.Tests.ps1](ExplicitEffects.Tests.ps1) exercises the public write, message and submit commands with ambient and explicit snapshots. It inspects saved YAML, queued text and local dry manifests. No credentials, network requests or live submissions are required.
