# Direct ETag replay

The first batch covers static single-artifact tasks and Cjwdev AD Permissions Reporter Free. Its two entries share one ZIP and still use the x64 embedded MSI to identify the package version. Each entry maps its own historical hash to the shared ETag. The tracker retains one download for that URL. Release notes still come from the same feed and are attached to the checked candidate.

The first run against legacy state must download, hash and read the installer even when the HEAD ETag matches. Legacy state cannot establish request or reader identity. Matching bytes, version and URLs produce an evidence-only write that preserves release metadata. Later checks can skip downloading on an exact ETag match. The tracker records ETags from successful downloads, bounds history, and verifies bytes when validator evidence is missing or different. It normally uses the shared WinINet probe and installer downloader rather than PowerShell's web request defaults. The default HEAD probe can fall back to GET on 405 or 501, and forced checks verify bytes without relying on the probe. Blueberry FBX keeps its header-only GET and browser user agent in a probe callback so the user agent does not leak into the download request.

Lower versions with changed bytes were previously submitted unconditionally after the legacy ETag and hash gates. The batch keeps that policy with `AllowRollback`. A same-version rebuild still reaches the submission path, but neither the task nor tracking sets `IgnorePRCheck`. Evidence-only updates do not print or submit. URL-only moves with the same bytes can now publish a state update without submitting a manifest. The tracker can also surface a changed reader version or a same-version rebuild on the mandatory first verification when the old ETag shortcut would have skipped the run.

Distinct-artifact tasks that wait for every ETag to advance are deferred. Version agreement does not preserve that gate. Tasks that switch between mutable and alternate versioned URLs, use the ETag as a rollout check after separate version discovery, or also validate LastModified are not migrated here.

Run the offline comparison from the root:

```powershell
$baseline = (Resolve-Path Sandbox/Evidence/direct-tracking).Path
$container = New-PesterContainer -Path ./Conformance/task-migrations/direct-etag/Replay.Tests.ps1 -Data @{
  BaselinePath = $baseline
  EvidencePath = Join-Path $baseline 'etag'
}
Invoke-Pester -Container $container
```

With no baseline parameter, the replay uses the pinned historical Git scripts. With the local baseline, it checks each original script hash against the inventory before replay. The test compares release fields in the checked candidate, adopted state and outgoing submission inputs. It records each route's I/O and write decision and checks cache cleanup. Tracking fields and synthetic signer observations are separate from release-field equality. Submission is intercepted before manifest generation; the existing tracked-batches suite separately exercises the full dry manifest path. Neither replay tests live vendor transport, real installer parsers for these payloads, or live PR decisions.

## Bulk pass

The staging script considers only owned deferred rows in the report. It verifies each original against the inventory and worktree, checks the lifecycle and reader AST, and validates the historical URL, ETag and SHA256 mapping for installer index 0. A task with neither state nor historical logs can pass as a new task. The script checks that discovery statements and version expressions survive the edit and that the only change inside the enrichment body is the state target.

```powershell
./Conformance/task-migrations/direct-etag/Stage-Bulk.ps1
./Conformance/task-migrations/direct-etag/Invoke-BulkReplay.ps1
./Conformance/task-migrations/direct-etag/Stage-Bulk.ps1 -Apply
```

Staging puts proposed scripts and the plan under `Sandbox/Evidence/direct-tracking/etag`. Replay runs one actual legacy and staged lifecycle per reader, enrichment, probe and publication shape. It substitutes a fixed discovery URL, synthetic parser results and local metadata. This separates lifecycle checks from the per-file source comparison without calling providers. The replay covers first verification, fast matches, header churn, new releases, updates, rollbacks, same-version rebuilds and force. It compares candidate and submission fields and observes print, write, queue and download effects.

Apply checks the replay against the exact plan and checks original and staged hashes again before writing. It updates only owned report rows and leaves the Git index alone. Held rows describe the behavior that stopped the edit. A missing legacy hash, for example, prevents the first verification from telling an unchanged old installer from a same-version rebuild.
