# Task lifecycle

## Scope

Declare `param($Context)` in `Script.ps1`. The worker passes a fresh data context from the `Task.Package` provider. Describe the release in task state and use the task commands for comparison, persistence, messaging, and submission. Do not call legacy class methods or merge manifest YAML from the task.

Use `Write-DumplingsTaskLog -Context $Context -Message 'Checking the update source'` for task messages. Omit `-Level` for a normal log or specify `Info`, `Verbose`, `Warning`, or `Error`. Both `PackageTask` and `SimpleTask` contexts initialize `Logs` so entries (and failure errors) surface in `Outputs/Status/status.json` via `Host.StatusReport`. Logging an error does not stop the task. Throw when continuing would publish an invalid update. For a recoverable exception use `Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_`.

Read these implementations when behavior is unclear:

- `Modules/Dumplings.Plugins/Plugins/Task.Package/Task.Package.psm1` and `Modules/Dumplings.Plugins/Plugins/Task.Commands/Libraries/Tasks/TaskUpdate.psm1` define the context and update decision. `TaskEffects.psm1` in the latter directory implements the separate state, message, and submission commands.
- `Modules/Dumplings.Plugins/Plugins/WinGet.Publication/WinGet.Publication.psm1`
- `Modules/Dumplings.Plugins/Plugins/WinGet.Update/Libraries/WinGet/WinGetManifestUpdate.psm1`
- `Core/README.md`
- `Modules/Dumplings.Plugins/README.md`

## Confirm the reference package

<a id="1-confirm-the-reference-package"></a>

Resolve the identifier before creating a directory:

```powershell
winget search 'Product Name' --source winget
winget show --id Vendor.Package --exact --source winget
```

Inspect the latest manifest's installer count, architecture, locale, type, scope, nested files, and Apps & Features shape. A normal submission reads that latest version as its reference. If the package does not exist yet, author and submit the package manifests first with `$author-winget-manifest`.

While that first PR awaits merge, the opt-in [pending-package fallback](../../../author-winget-manifest/references/submission/pending-packages.md) can supply the reference. Select trusted authors explicitly and run a dry submission before enabling PR updates. Bound publication services configure `PendingPackage` and `ExistingPackage` policies on the publication instance and ignore legacy task or preference keys. Existing packages use published manifests unless a reviewed policy selects a newer trusted pending version.

## Create the task files

<a id="2-create-the-task-files"></a>

Create this layout:

```text
Tasks/Vendor.Package/
+-- Config.yaml
`-- Script.ps1
```

Start with:

```yaml
Type: PackageTask
WinGetIdentifier: Vendor.Package
Skip: false
```

The root preset selects the `Task.Package` provider. Its `Plugin.psd1` declares `TaskType = 'PackageTask'` for use with a flat config. An opted-in task can use [task-scoped preset rows](../../../../../Core/README.md#scoped-task-presets) instead. Put task settings in the provider row's `config`. Config maps merge recursively, while arrays replace existing values without appending. Command dependencies make modules available, while runtime bindings select named service instances. See [preset composition](../../../use-dumplings-functions/references/plugin-loading.md#compose-the-root-preset).

A missing `publish` binding inherits any configured `WinGet.Publication` binding from the root preset. An explicit `bind.publish: []` disables publication for that task. With no effective `publish` binding, submission fails closed.

For a bound publisher, configure author blocking, PR replacement and `RemoveLastVersion` on [WinGet.Publication](../../../../../Modules/Dumplings.Plugins/Plugins/WinGet.Publication/README.md). Do not duplicate those settings in the task. StateFormat 2 receipts retain the original snapshot and target for delayed `Ice.ps1` delivery. Changing the active repository does not redirect old metadata retries to the new target.

Do not create `State.yaml` by guessing the current state. Review a dry run first. The next accepted update with writes enabled initializes the selected [state format](state-version-cache.md#model-the-current-state).

Common configuration fields:

| Field | Use |
| --- | --- |
| `Type` | Use `PackageTask` for WinGet state and submission; use `SimpleTask` for a shared provider or another task without package state. |
| `WinGetIdentifier` | Existing package read and updated by `Submit-DumplingsTaskManifest`. |
| `DependsOn` | Explicit provider tasks that must complete first. |
| `CheckVersionOnly` | Skip ordinary URL validation, comparison, and source-identity warnings. Use only when version is the intended comparison signal. |
| `WinGetReplaceMode` | Replace the effective installer set from task entries without updating every existing installer. Use only after reading the matching rules. |
| `RemoveLastVersion` | Explicitly control removal of the previous manifest version. |
| `SkipInstallerAnalysis` | Preserve existing parser-managed metadata while still downloading, hashing, formatting, and validating. Use only for a reviewed parser limitation. |
| `WinGetNewPackageIdentifier` | Submit to a new identifier, such as a deliberate major-version namespace migration. |
| `WinGetExistingPackageAction` | Optional per-task override (`NewPullRequest` or `UpdatePullRequest`) for `WinGet.Publication`'s `ExistingPackage` policy. |
| `InstallerVerification` | Static trust roots and verification mode for detached checksum files and OpenPGP/Minisign/PEM signatures. See [installer verification](../sources/installer-verification.md). |
| `Notes` | Add a short operational note to task output. |

Do not set `IgnorePRCheck`, `SkipPRCheck`, or repository overrides as routine boilerplate. They change submission safety and require a package-specific reason.

## Prepare and complete an update

<a id="3-write-the-ordinary-lifecycle"></a>

For a new task, check a candidate after discovering the required version and installer URLs. Enrich the detached `CandidateState` when `NeedsMetadata` is true, then complete that decision. The ordinary check does no installer I/O. See `Task.Commands` for explicit prior state and custom effects.

Use `-RecordCheck` with ordinary comparisons when status and comparison logs must survive a failed enrichment. Some migrated tasks still change `$Context.CurrentState` because existing variables refer to its installer entries. These tasks pass that state explicitly to completion. For tracking, keep the verified hashes and tracking record on `$Update.CandidateState`. A change to `Version` or installer URLs after the check requires a new decision. Only the latest decision for that context can complete, and running completion again does not retry its effects.

For example, after a configured GitHub source has yielded the expected release and installer:

```powershell
$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
```

Custom tasks that inspect `$Update = Get-DumplingsTaskUpdate -Context $Context -RecordCheck` (or `$Update.Status` / `$Update.Outcome`) can still run custom effect sequences using `Write-DumplingsTaskState`, `Send-DumplingsTaskMessage`, and `Submit-DumplingsTaskManifest`. In a `switch -Regex ($Update.Status)` cascade, each matching clause runs. Adding `break` after a write branch would skip later notification and submission branches.

`Get-DumplingsTaskUpdate` records these status tokens on `$Update.Status` and `$Context.Status`:

| Status | Meaning | Ordinary action |
| --- | --- | --- |
| `New` | No prior state exists. | Review and write a baseline; do not submit. |
| `Changed` | Installer URLs changed while the version did not. | Write and notify; pass `-SubmitOnChanged` to `Get-DumplingsTaskUpdate` when URL-only same-version updates should submit (for example adding new localized installers at the same version). |
| `Updated` | `[ChunkVersion]` says the version increased. | Write, notify, and submit. |
| `Rollbacked` | The discovered version is lower. | Warn and retain prior state; pass `-AllowRollback` to `Get-DumplingsTaskUpdate` when rollback updates should be accepted and submitted. |

`-Force` adds both `Changed` and `Updated` flags, even when a task also has `New`. It does not bypass the validation of required state or enable submission on its own.

For packages split by year or major version (where one upstream source serves the latest release and a major/year bump submits under a new `WinGetNewPackageIdentifier`), emit the deterministic literal `PackageName` entry directly inside `if ($Update.NeedsMetadata)` alongside `ReleaseNotes` and `ReleaseNotesUrl`, and pass `WinGetNewPackageIdentifier` via `-SubmissionOptions` only when the major/year segment changes:

```powershell
if ($Update.NeedsMetadata) {
  # PackageName (en-US)
  $Update.CandidateState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'PackageName'
    Value  = "Product 20$($Update.CandidateState.Version.Split('.')[0])"
  }
}
$SubmissionOptions = [ordered]@{}
if ($Update.CandidateState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[-1]) {
  $SubmissionOptions['WinGetNewPackageIdentifier'] = "Vendor.Product.$($Update.CandidateState.Version.Split('.')[0])"
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update -SubmissionOptions $SubmissionOptions
```

Because the literal `PackageName` string is plain YAML data (unlike `[scriptblock]` in-place transforms), it works natively with `Complete-DumplingsTaskUpdate`, `Log_*.yaml`, and `-RecoverableSubmission`, and travels safely inside saved snapshots alongside `Ice` (`Ice.Fields` itself only accepts `ReleaseNotes`, `ReleaseNotesUrl`, and `ReleaseTime`).

Follow the [release metadata failure boundary](../release/workflow.md#failure-boundary-and-ordering). Keep required downloads and version parsing outside the recoverable blocks and before completion.

## Validate the task

<a id="8-validate-the-task"></a>

Run the narrowest checks first:

```powershell
.\Core\Index.ps1 -Name Vendor.Package -Dry -PassThru -ThrottleLimit 1 -EnableWrite $false -EnableMessage $false -EnableSubmit $false
.\Core\Index.ps1 -Name Vendor.Package -Force -EnableSubmit -Dry -ThrottleLimit 1 -EnableWrite $false -EnableMessage $false
Invoke-ScriptAnalyzer .\Tasks\Vendor.Package\Script.ps1
git diff --check
```

Use explicit `-Dry` on both runs and override inherited write and message preferences to false. `-Dry` prevents task state writes and manifest publication mutations, while messaging uses its own gate (`-EnableMessage`), so `-Dry` alone is not a general read-only switch. `-PassThru` only returns detached results. The second command forces manifest generation under the configured download, hash, and analysis policy. Scoped `WinGet.Publication` places its dry-run output under `Outputs/WinGet/Publications/<PublicationId>/<PackageIdentifier>/<PackageVersion>/`.

To validate against unmerged local manifests, `WinGet.Publication` uses the configured `winget-read-chain` in `Presets/winget-repository.yaml`, which reads `WinGet.Repository.Local` (`../../winget-pkgs`, warning locally once if Git `HEAD` is older than `StaleWarningDays: 7`) first and falls back to `SpecterShell/winget-pkgs` (`SyncUpstream: true` lazily syncs the fork at most once per non-dry run while keeping `-Dry` and standalone reads side-effect-free).
