# Task state, versions, and installer cache

## Model the current state

<a id="4-model-the-current-state"></a>

Use these top-level fields:

- `Version`: source version used for state comparison.
- `RealVersion`: optional manifest `PackageVersion` when it must differ from the source comparison version. `Xmind.Xmind` demonstrates this split.
- `Installer`: installer-state dictionaries consumed by manifest updating.
- `Locale`: locale field mutations consumed by manifest updating.
- `ReleaseTime`: converted to installer `ReleaseDate` unless an installer entry supplies its own date.
- `InstallerTracking`: per-artifact validators, SHA256, request identity digests, and resolved versions recorded by `Get-DumplingsTaskUpdate -InstallerTracking`. These fields belong to task state. Legacy `ETag`, `Hash`, `LastModified`, and `ContentLength` keys require explicit mappings in the [versionless workflow](../sources/versionless.md).
- `InstallerSignatures`: framework-owned Authenticode history, separate from manifest fields. With numbered state, late observations go to `Data.yaml` while leaving the accepted snapshot intact.

Validate that every selected asset exists and that all architecture variants report a consistent release version. Do not silently publish only whichever asset happened to be first in an API response.

For ordinary tasks, the state writer creates a timestamped `Log_*.yaml` and points `State.yaml` at it. The four-file state contract is opt-in with `StateFormat: 2`: `Config.yaml` owns policy, `State.yaml` is the comparison checkpoint, `Log_<number>.yaml` is an immutable accepted snapshot, and `Data.yaml` holds mutable follow-up work and receipts. `WriteCheckpoint: false` leaves the checkpoint untouched without disabling enabled snapshot and data writes. Let the framework create runtime state files. Do not rename existing snapshots or guess a checkpoint to adopt the numbered format.

For an update-only API, see [Postman](../../../../../Tasks/Postman.Postman/Script.ps1). Save only the non-secret request inputs that yielded the release, including its source cursor. On confirmed no-update in a forced run, `Get-DumplingsTaskPreviousCursor` can recover an earlier distinct source version. Verify that replay produces the intended release or a genuinely newer one. Do not accept whatever version the replay returns or substitute the manifest version for the cursor.

Deferred metadata requires `StateFormat: 2`, supported `Ice.Fields`, and a nonnegative `Ice.RetryRuns`. Zero disables automatic retries. Register the lookup after an accepted decision and before completion. When an active uncompleted `PendingTaskUpdate` exists, `Register-DumplingsTaskIce` automatically targets `$Update.CandidateState` (or pass `-Update $Update` explicitly; `-Update` and `-CurrentState` are mutually exclusive, and superseding a decision clears any prior `IceSnapshot`). A task's `Ice.ps1` receives `-Target`, `-Lookup`, `-Fields`, and `-Response`. Reuse the discovery response in memory. Save serializable lookup inputs only, and verify the exact target when retrying. Return only requested values the response proves. Missing optional fields do not block the initial submission. The worker saves recovered fields before retrying delivery, without rewriting their numbered snapshot. Preview Ice extraction and WinGet schema limits without running discovery or downloading installers using `Utilities/Testing/Test-TaskMetadataPreview.ps1 -Name <TaskName>` (use `-OfflineOnly -Response <obj>` for offline `GitHubReleaseBody` verification; note that custom `Ice.ps1` scripts execute locally without network sandboxing).

With an effective `publish` binding, registration captures its original repository identities and base refs. Delivery matches the saved snapshot receipt, version and locale. Renaming a service instance preserves routing, while replacing its repository or root does not redirect historical work. Multi-target retries retain completed targets. An explicit empty binding disables this delivery path. Without a binding, the existing submission route remains in use.

For an unmodified GitHub release body already known to contain notes for a single locale, use the [GitHub release-body handler](../../../../../Conformance/ice-github-bulk/README.md). Pass the release object to `Register-DumplingsTaskIce -GitHubRelease`. The handler uses the exact release ID or tag on retry. Keep a custom reader for bodies that require section selection, removal of download links, or per-language extraction.

Tasks that already depend on the same vendor catalog can share its metadata reader. Set `Ice.Handler: TaskDependency` and `Ice.ProviderTask` to the quoted shared task name from `DependsOn`. The [LabChart reader](../../../../../Tasks/%23ADInstruments/Ice.ps1) saves the product page slug for retries and checks its title against the catalog version. The MSI version identifies the manifest to update. A page that has rolled forward cannot supply notes for the earlier version.

For independent localized sources, list their locales in `Ice.Locales` and register each with its own `Target.PackageLocale` and lookup arguments. One snapshot can then track separate retry budgets and delivery outcomes. Put the source for the release date first: only the first locale requests `ReleaseTime`.

## Use RealVersion only when needed

<a id="5-use-realversion-only-when-needed"></a>

`Version` and `RealVersion` have different responsibilities:

- `Version` is the upstream release or build version. The ordinary task comparison uses `[ChunkVersion]` against the previous `Version`, so keep the components needed to distinguish upstream releases.
- `RealVersion`, when present, becomes the WinGet manifest `PackageVersion`, the output-directory version, and the version used in the submission branch, commit, and pull-request lookup. It does not participate in `Get-DumplingsTaskStatus`.
- When `RealVersion` is absent, submission uses `Version` as `PackageVersion`.

Use `RealVersion` only when the best upstream change-detection version must differ from the canonical version authored in winget-pkgs. Common cases are:

- A feed or download URL includes an extra build component needed to detect every release, while the package uses the shorter product version. `Readdle.Spark`, `Zoom.ZoomRooms`, and `#IQM2.MinuteTraq` use this pattern.
- The source version is available before downloading and is suitable for `Get-DumplingsTaskStatus`, but the authoritative manifest version must be read from the changed installer. `Xmind.Xmind`, `ZWSOFT.ZWCAD.*`, and `Zoom.ZoomVDIUniversalPlugin` demonstrate this split.

For an evidence-backed source transformation, assign both values before checking the update. For example, if the publisher uses the first three build-version components as its product version:

```powershell
$Context.CurrentState.Version = [string]$Release.BuildVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('.')[0..2] -join '.'
```

When the manifest version is available only from installer analysis, check the source version first. If `NeedsMetadata` is true, cache and inspect the installer and assign `$Update.CandidateState.RealVersion` outside a recoverable `try`/`catch`. Do this before completion and before fetching any additional optional sources.

Do not use `RealVersion` when `Version` can already be the correct WinGet `PackageVersion` without missing upstream updates. Never use it to conceal an uncertain version mapping. If multiple upstream versions collapse to one `RealVersion`, expect same-version manifest updates and verify that this matches the publisher's versioning and winget-pkgs policy.

## Reuse downloaded installers

<a id="7-reuse-downloaded-installers"></a>

With `-InstallerTracking`, the task scope owns the files the tracker downloads. Enrich the decision's `CandidateState` before completion. Do not download the files again or copy the decision into `CurrentState`. Verified hash evidence stays in `InstallerFileEvidence` outside serialized state. Manifest updating invalidates it when the file identity changes.

When a task must inspect an installer to discover its version or confirm a hash, register the file before parsing it:

```powershell
$Url = $Context.CurrentState.Installer[0].InstallerUrl
$Context.InstallerFiles[$Url] = $InstallerFile = Get-TempFile -Uri $Url
$VersionEvidence = Read-ProductVersionFromExe -Path $InstallerFile
```

The worker owns the cached file and reuses it for hashing and installer analysis. Leave it in place. By default, a publisher-supplied `InstallerSha256` lets submission proceed without downloading a missing file. Set `WinGetInstallerAcquisitionPolicy: Full` in the task config when signer or installer evidence requires complete bytes. Use `CachedOnly` to prohibit a fresh download. Without a complete cached file, that policy requires a supplied hash and leaves it unverified. A mismatch against complete bytes stops submission. Never register a range response as a complete installer.

The framework observes signatures when complete files are already available. It does not download solely to establish a baseline. Signer changes, verification failures, and loss of a signature warn without blocking. See [signature history and ownership](../../../../../Modules/Dumplings.Plugins/Plugins/Task.Package/README.md#task-providers). A matching signer does not prove installer safety.

Prefer one aggregate `Get-<Family>Info` call when family-specific inspection is unavoidable. Do not call several `Read-*` helpers against the same installer.

`Read-ProductVersionFromExe` returns the trimmed PE resource string with suffixes such as `+d6e55d8f98` intact. Treat it as supporting evidence. Do not use it as the manifest version when the installed ARP or authoritative source disagrees, and do not strip suffixes without evidence.

If the downloaded file is an unsupported custom EXE wrapper and the required version or ARP identity exists only in a nested MSI, follow [Custom EXE wrappers with nested MSI](../sources/wrappers-and-providers.md#custom-exe-wrappers-with-nested-msi). That fallback keeps the outer file cached, extracts only the verified payload, and parses the MSI once with `Get-MsiInstallerInfo`.
