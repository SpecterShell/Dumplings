# Versionless installer sources

Use installer change tracking when no official feed, page, API, redirect, or browser source exposes the package version. `BitSum.ProcessLasso.Beta` now uses the official JSON feed and should not be copied as a Last-Modified example.

## Task workflow

Populate installer entries, call `Get-DumplingsTaskUpdate` with tracking options, fetch optional metadata only when requested, and complete the decision.

```powershell
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://example.com/setup.msi'
}
$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator = 'ETag'
  ReadVersion = { param($Path, $Installer) Import-DumplingsPlugin 'Installer.MSI'; Read-ProductVersionFromMsi -Path $Path }
}
if ($Result.NeedsMetadata) {
  # Fetch optional release notes in a separate guarded block.
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
```

The check can probe, download, and hash complete installer bytes, but does not publish. Enrich the detached `CandidateState` when requested. Completion adopts accepted state and registers its retained files for the manifest updater. Follow the [ordinary decision lifecycle](../task/lifecycle.md#prepare-and-complete-an-update) for supersession and repeat completion.

Inspect `Outcome`, `NeedsMetadata`, `Accepted`, `ShouldWrite`, `ShouldMessage`, `ShouldSubmit`, and ordered `Artifacts`. An artifact reports `Key`, `InstallerIndex`, `Downloaded`, `Path`, `Sha256`, `Version`, and `RealVersion`. `Path` is null after a fast validator match. These results include runtime state and must not be serialized. A manifest update may therefore have a checked hash but no local artifact to analyze. See [acquisition and parsing](../manifest/update-contract.md#download-and-parser-updates).

| Outcome | Completion |
| --- | --- |
| `Unchanged` | No write, message, or submission. |
| `EvidenceChanged` | Preserve package, installer, and locale metadata; write refreshed tracking only. |
| `New` | Print and write; no message or submission. |
| `Updated` | Upstream version increased or derived `RealVersion` changed. Print, write, message, submit. |
| `Rebuilt` | Same version, changed bytes: print, write, message, submit. |
| `Changed` | URL-only change with identical bytes: print, write, message. |
| `Rollbacked` | Warn and retain accepted state; no publishing unless `AllowRollback = $true`. |
| `OlderLastModified` | With the timestamp guard enabled, warn and keep the previous state without downloading or publishing. |
| `Forced` | Download and read every artifact; use the normal forced publishing gates. |

Every write, message and submission still respects task and runner settings. Rebuilds do not set `IgnorePRCheck`. Other-author blocking, identical-PR detection, empty-change rejection and submission claims remain active. By default a regressed Last-Modified timestamp triggers hash verification.

## Options

| Option | Contract |
| --- | --- |
| `Validator` | `Auto` (default), `ETag`, `LastModified`, `ContentLength`, `Header`, `Hash`, or `Value`. |
| `ValidatorValue` | Required non-secret scalar string (no control characters, max 4096 chars) when `Validator = 'Value'`. Skips HTTP probes and reacts whenever the passed string changes (ordinal comparison). |
| `ReadVersion` | Required synchronous scriptblock receiving `(Path, Installer)`. Return one nonempty string or `{ Version; RealVersion }`. Select the actual package version; the engine does not guess a parser property. |
| `HeaderName`, `SelectValue` | Custom checksum header and optional scriptblock receiving its value array and returning one opaque value. Used by `Header`, or first in `Auto`. Return null for unavailable evidence. |
| `Method` | Probe `HEAD` (default) or `GET` without reading a body. The built-in probe retries HEAD responses 405/501 with GET. |
| `Headers`, `UserAgent`, `Proxy` | Shared probe/download request settings; existing transport retry limits and cancellation still apply. |
| `Installers` | Array of overrides, each with `InstallerIndex` and its changed options. Index selects today's entry; it is not its persistent identity. |
| `Key` | Explicit stable artifact identity for ambiguous or scriptblock/query-based selectors. Use a non-secret label such as `machine-x64`; never pass a URL or credential. |
| `VersionKey` | Optional stable revision for the reader's external dependencies. Change it when captured values or helper semantics change without changing the reader scriptblock. |
| `AllowRollback` | Explicit opt-in (`[bool]`, also available as top-level `-AllowRollback` on `Get-DumplingsTaskUpdate`) to publishing a lower parsed package version. |
| `SubmitOnChanged` | Explicit opt-in (`[bool]`, also available as top-level `-SubmitOnChanged` on `Get-DumplingsTaskUpdate`) to submitting when `Outcome` is `Changed` (URL changed with identical bytes). |
| `NotifyOnChanged` | Strict `[bool]` (top-level only, default `$true`). Set to `$false` for silent URL-only promotions (`ShouldWrite = $true`, `ShouldMessage = $false`, `ShouldSubmit = $false`) unless `SubmitOnChanged` is also enabled. |
| `ResolveInstallerUrl` | Optional scriptblock (`param($Version, $RealVersion, $Installer, $Path)`) for dual-identity probe-to-versioned-archive URL promotion (`$Path` is `$null` on fast-match or `OlderLastModified` unpromoted retry). Return `$null`/empty/same URL when the archive is not yet published (HTTP `404`/`410` ONLY — auth, throttling, 5xx, and transport errors MUST throw), an absolute HTTP(S) destination URL string, or `@{ InstallerUrl; Verification; ReuseProbeOnMatchingDestinationChecksum }`. Path B (default) downloads the destination directly and verifies exact SHA-256 byte equality against the probe; Path A (`ReuseProbeOnMatchingDestinationChecksum = $true`) skips the second download ONLY when `Verification` provides an independently fetched destination `Enforce` exact 64-hex SHA-256 `ExpectedHash` matching the probe bytes. |
| `ResolveUrlKey` | Optional non-secret string revision hashed with `ResolveInstallerUrl` into `ResolveUrlIdentity`. Change it when external resolver URL templates or dependencies change without editing the scriptblock text. |
| `Verification` | Optional detached checksum/signature specification for tracked installers; see [installer verification](installer-verification.md). |
| `SkipOlderLastModified` | Strict `[bool]`. With `Validator = 'LastModified'`, skip the entire update if a timestamp goes backwards on the same artifact key (same URL by default). Force bypasses this guard. Use it for tasks that already reject older timestamps, independently of their version rollback policy. |
| `SkipOlderLastModifiedScope` | `'SameUrl'` (default) or `'AnyUrl'` (requires `SkipOlderLastModified = $true`). Use `'AnyUrl'` for dynamic-URL `LastModified` tasks so an older timestamp on a different URL still vetoes per artifact key (requiring an unambiguous historical row match on legacy bootstrap). Equal timestamps on a new URL proceed to download and inspect. The accepted timestamp is persisted separately in `LastAcceptedLastModified` so the guard survives even if a download response omits `Last-Modified` (while fast-matching still requires a download-response validator). |
| `LegacyBaseline` | Optional selector-keyed list of legacy baselines (`ETag`, `LastModified`, `ContentLength`, or `Header`, plus optional `InstallerUrl`, exact 64-hex `Sha256`, and strict `[bool]` `Promoted`) for migrating snapshots without `InstallerTracking` or per-row `InstallerSha256`. Throws on contradiction against a matched `LastState` row. |
| `Probe`, `Download`, `RequestKey` | Custom endpoint callbacks and a required non-secret request identity revision. |

`Auto` tries a configured checksum header, ETag, Last-Modified, Content-Length, then downloaded SHA256. Explicit modes never silently switch to a weaker fast validator: missing, multiple, or malformed values require a download. ETags and checksum values compare exactly, including case. Dates normalize to UTC and lengths to nonnegative integers. Base64 MD5, CRC64, multipart ETags, and other checksum encodings remain opaque. They are never assigned to `InstallerSha256`.

```powershell
$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator = 'Header'
  HeaderName = 'x-goog-hash'
  SelectValue = { param($Values) @($Values) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_.StartsWith('md5=') } | ForEach-Object { $_.Substring(4) } }
  ReadVersion = { param($Path, $Installer) Read-ProductVersionFromExe -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
```

Unchanged dates and lengths do not prove unchanged bytes. `Hash` downloads and verifies SHA256 every run but can reuse the version if the bytes and reader identity match. `Value` skips HTTP header probes and compares the caller-supplied `ValidatorValue` (for example an upstream release JSON SHA-256 digest or build ID) with ordinal string equality; values are stored verbatim in state and must be non-secret. If a new `ValidatorValue` arrives while downloaded installer bytes still match the prior SHA256 (such as during CDN propagation lag or migration from another validator), the unconfirmed token is not cached until installer bytes actually update; first-observation tasks have no prior byte baseline to verify against. Exception: when migrating a legacy snapshot whose bytes are confirmed unchanged (`ConfirmedSameBytes`) AND the same row enforces `Verification = @{ ExpectedHash = ...; ChecksumAlgorithm = 'SHA256'; Mode = 'Enforce' }` with `ValidatorValue` matching the verified SHA256, the digest token caches immediately so the next poll fast-matches without re-downloading the installer. `-Force` also bypasses version reuse. The probe requires HTTP 200 before accepting headers. Authentication and transport failures stop the check. The workflow sends no conditional HTTP requests.

```powershell
$Sha256Sum = (Invoke-RestMethod -Uri "${InstallerUrl}.sha256sum").Split()[0].ToUpperInvariant()
$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator      = 'Value'
  ValidatorValue = $Sha256Sum
  Verification   = [ordered]@{
    ExpectedHash      = $Sha256Sum
    ChecksumAlgorithm = 'SHA256'
    Mode              = 'Enforce'
  }
  ReadVersion    = { param($Path, $Installer) Read-ProductVersionFromExe -Path $Path }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
```

Delivery Optimization may complete a valid download without exposing HTTP status. That file can still supply SHA256/version evidence, but no header validator is accepted. For its completed ranged transfers, partial-response Content-Length is excluded from tracking.

## Multiple installers and tracking evidence

Every selected installer must resolve to the same `Version` and `RealVersion`. Shared requests download and hash once, but each architecture/scope-specific reader still runs when its bytes or reader change. A staged architecture rollout fails without advancing accepted state. Default keys derive from literal locale, architecture, type, nested type, and scope selectors, excluding URL and list order. Duplicate selectors and query/scriptblock selectors require explicit keys. Changing request settings invalidates fast reuse. Differing requests for the same URL are rejected because the existing `InstallerFiles` cache is URL-keyed.

Replace direct comparisons of ETag, Last-Modified, checksum headers, file hashes or Content-Length with this template when they track the submitted artifact. Use `Validator = 'Hash'` when tracking by SHA256, or `Validator = 'Header'` for a vendor checksum header. Keep custom logic when the old comparison gates multiple artifacts together, tracks a discovery file separately from the submitted file, or controls additional submission conditions that the template does not express.

```powershell
$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator = 'LastModified'
  Installers = @(
    @{ InstallerIndex = 0 }
    @{ InstallerIndex = 1 }
  )
  ReadVersion = { param($Path, $Installer) $Version = (Read-ProductVersionRawFromExe -Path $Path).ToString(); @{ Version = $Version; RealVersion = $Version.Split('.')[0] } }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
```

Accepted evidence is stored under `InstallerTracking.SchemaVersion = 1` and `InstallerTracking.Artifacts`, keyed by artifact identity. Records contain digests of request/source/reader identity, validator kind/name, up to 16 accepted values for the current SHA256, and resolved versions. Changed bytes reset validator history. Only actual download-response validators are added. Missing download validators disable subsequent fast reuse. Do not rewrite `State.yaml` or historical logs during a script migration.

## Custom endpoints and ownership

`Probe(Uri, Options)` runs synchronously in the task runspace and must return one `{ StatusCode = 200; Headers = <dictionary>; RequestUri = <final URL> }` record. `Download(Uri, DestinationPath, Options)` returns one `{ Path; OwnsFile; Response }` record, with optional `Response` following the same contract. Prefer writing to the supplied resolved destination. A different returned file is borrowed unless `OwnsFile = $true`; callback-supplied hashes are ignored and computed from the actual file. A callback that throws owns cleanup of any extra paths it created. The workflow removes its supplied destination. `RequestKey` must change when external callback request settings change. Do not embed secrets in keys.

Never change the installer inside `ReadVersion`, dispose the retained installer yourself, or store credentials, bodies, responses, or paths in task state. Readers may use local temporary extraction directories with `finally` cleanup. Successful downloads stay registered for manifest parsing until worker cleanup. Failed checks remove only workflow-owned files. Verified hashes are reused by manifest updating while the file identity still matches, and are recomputed after a detected file change.

## Probe-to-archive URL promotion (`ResolveInstallerUrl`)

Use `ResolveInstallerUrl` when a task probes a mutable `/latest/` URL to discover the version and bytes, then publishes a versioned archive URL once it exists:

- **Resolver error discipline**: Return `$null` **only** when the archive endpoint returns a recognized missing-resource status (`404` or `410`). Re-throw `401`/`403`, `429`, `5xx`, transport, and malformed-checksum errors so transient failures never demote an accepted archive URL.
- **Path B (default)**: Downloads the promoted archive directly (stripping `Authorization`, `Proxy-Authorization`, and `Cookie` on cross-origin URLs) and enforces exact SHA-256 byte equality against the probe bytes (`$DestSha256 -ceq $ProbeSha256`). Any `N`/`N-1` mismatch throws fail-closed before state writes, messages, or submissions.
- **Path A (explicit opt-in)**: Set `ReuseProbeOnMatchingDestinationChecksum = $true` ONLY when `Verification` supplies an `Enforce` exact 64-hex SHA-256 `ExpectedHash` obtained independently from the destination's own checksum endpoint (such as Oracle's `${ArchiveUrl}.sha256` — never copied from the probe's checksum). If a new release's destination `.sha256` sidecar returns `404`/`410`, fall back to Path B by returning `@{ InstallerUrl = $ArchiveUrl }`.
- **Delayed promotion & silent writes**: Unpromoted releases retry `ResolveInstallerUrl` on unchanged validator fast-matches (and on single-row `OlderLastModified` probes without advancing the timestamp watermark). Set `NotifyOnChanged = $false` when delayed URL promotion should write silently without sending a Telegram message.
- **No silent demotion or downgrade**: Once a release is promoted or has an enforced destination policy, subsequent polls cannot silently demote to the probe URL on archive disappearance or drop/downgrade the enforced destination verification policy.

## Examples and remaining migrations

Use `1IC.BPMN-RPAStudio` for MSI/ETag, `AnyDesk.AnyDesk` for Last-Modified, `Ardisk.Ardisk` for Content-Length, `Alibaba.Taobao` and `Bazwise.FolderSizeExplorer` for checksum selection, `ABC.PowerExtension` for GET/user-agent settings, `Untis.Untis.2026`, `Cjwdev.ADAccountResetTool`, and `CoralCreek.SQLiteExpert.Personal` for multiple architectures, and `Amazon.EC2Launch`, `BandicamCompany.Bandicut`, `360.NamiAI`, and `Oracle.JDK.25` for `ResolveInstallerUrl` promotion. Keep multi-installer tasks whose primary/companion files have non-comparable version schemas or bespoke bootstrapper/metadata contracts custom. Inventory candidates with `Utilities/Testing/Get-TaskMechanicsInventory.ps1 -InstallerTracking`. Its matches require review and do not authorize bulk migration.
