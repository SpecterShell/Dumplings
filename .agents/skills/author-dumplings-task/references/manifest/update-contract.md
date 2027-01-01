# Task state to WinGet manifest contract

## Contents

- [Data flow](#data-flow)
- [Installer entry matching](#installer-entry-matching)
- [Update mode and replace mode](#update-mode-and-replace-mode)
- [Explicit installer overrides](#explicit-installer-overrides)
- [Download and parser updates](#download-and-parser-updates)
- [Release date](#release-date)
- [Locale entries](#locale-entries)
- [Post-processing](#post-processing)

## Data flow

```text
Script.ps1
  `-- CurrentState.Version / Installer[] / Locale[] / ReleaseTime
          |
          v
Submit-DumplingsTaskManifest
  `-- WinGet.Publication (bound publication service)
        +-- read latest reference manifest
        +-- Update-WinGetManifest
        |    +-- match installer entries
        |    +-- download or reuse cached installers
        |    +-- hash and statically parse installers
        |    `-- apply locale entries
        +-- optimize field levels and redundant ARP fields
        +-- serialize and validate
        `-- write dry output or submit a pull request
```

Task state describes an update to apply on top of the existing manifest. Existing author intent remains the baseline unless an entry explicitly overrides it or a trusted parser refreshes a field that already exists.

Manifest publication runs through the task's bound `WinGet.Publication` service, which selects its repository, destination, and manifest schema version (an explicit publication `ManifestVersion` wins; otherwise task `WinGetManifestVersion` applies, falling back to the packaged manifest schema default). See [task-scoped publication](../task/lifecycle.md#create-the-task-files). Follow [manifest format and validation](../../../author-winget-manifest/references/manifest/formatting-and-validation.md) and omit schema versions from task state.

## Installer entry matching

Without `Query`, these fields select an existing effective installer:

- `InstallerLocale`
- `Architecture`
- `InstallerType`
- `NestedInstallerType`
- `Scope`

They are matching keys and are not copied back as overrides. All matching keys present in the task entry must exist with the same case-sensitive value in the old effective installer. The last matching task entry wins. Every old installer must match an entry, or update mode throws.

An omitted matching key is a wildcard: it places no restriction on that field. Do not write `Scope = '*'` or use `$null` for this purpose. When one installer asset supports both existing scopes, omit `Scope` and use one task entry to update both `user` and `machine` entries while preserving their scopes:

```powershell
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Release.X64Url
}
```

Keep selectors that distinguish different assets, and always include `InstallerType` (plus `NestedInstallerType` when `InstallerType = 'zip'`) on every `$Context.CurrentState.Installer +=` entry. Omit `Scope` whenever two installer entries with different scopes share the same `InstallerUrl` — the framework imputes both entries automatically when `Architecture` and `InstallerType` match. Add `Scope` only when separate URLs exist for `user` and `machine` builds. These wildcard rules apply to normal update mode. Replace mode builds the installer set from task entries and needs explicit entries for the scopes to retain.

Example for two existing WiX entries:

```powershell
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  InstallerUrl  = $Release.X86Url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $Release.X64Url
}
```

The architecture and type identify the old entries. `InstallerUrl` is applied. The updater removes the old hash and release date, downloads each new URL, and recomputes them.

Use `Query` when the selector differs from the values to write:

```powershell
$Context.CurrentState.Installer += [ordered]@{
  Query        = [ordered]@{ Architecture = 'x64'; Scope = 'machine' }
  InstallerUrl = $Release.X64Url
}
```

A dictionary `Query` uses case-sensitive values. A scriptblock `Query` receives the old installer through the pipeline and must return a truthy value for a match. When `Query` exists, the other fields act as overrides. Include only intended changes. `RawTherapee.RawTherapee` demonstrates a dictionary query.

## Update mode and replace mode

Normal mode iterates over every old installer and updates it from the last matching current-state entry. It preserves the installer set and is safest for routine release updates.

`WinGetReplaceMode: true` iterates over current-state entries and copies the first matching old installer for each before applying its overrides. It fails if an entry has no matching base. Use `Query` to select a base when a replacement changes architecture, scope, or family, then supply the fields to write. `Xmind.Xmind` retains the ARM64 entry only when its version matches x64.

## Explicit installer overrides

Any non-`Query` key must be a valid installer schema property. Explicit values take priority over parser output. Use this for source-authoritative data or an intentional manifest change; avoid repeating data the installer parser can read.

Omit unchanged author-controlled fields from task entries. The updater copies the existing effective installer before applying changes, so a ZIP task can omit `NestedInstallerFiles` entirely when every `RelativeFilePath` and `PortableCommandAlias` stays unchanged. Include that array only when a nested path changes with the version, and keep any aliases and other entries that still apply. Do not supply an empty array to mean unchanged.

Choose where to populate a dynamic `RelativeFilePath` based on whether it requires downloading the archive:

- If `RelativeFilePath` can be derived deterministically from the asset name or version without downloading (for example, using `Split-Path -LeafBase` rather than C# `[IO.Path]` methods), set `NestedInstallerFiles` directly in `$Context.CurrentState.Installer`.
- If `RelativeFilePath` cannot be resolved without opening the archive, download the installer and populate `$Update.CandidateState.Installer[N]['NestedInstallerFiles']` inside `if ($Update.NeedsMetadata)` (as in `jorgeio.flaco`) so unchanged workflow runs do not download the archive.

Omission of static fields does not remove the requirement that every existing installer match a task entry in normal update mode. Volatile hashes and release dates are recomputed, and existing parser-owned fields may still be refreshed.

Useful explicit cases include:

- `NestedInstallerFiles` when a release changes the path inside an archive.
- `InstallerSwitches` when the new release changes verified behavior.
- `ProductCode` or `AppsAndFeaturesEntries` only when authoritative source or VM evidence is stronger than the parser and the existing manifest must change.
- `ReleaseDate` when one installer has a date different from `ReleaseTime`.

Do not put task-only keys beside installer schema fields. Persist ETags and other change evidence at the top level of `CurrentState`.

## Download and parser updates

The updater first reuses complete cached bytes, including files registered in `$Context.InstallerFiles`. Acquisition, hashing, and analysis are separate decisions. Under the default `Full` policy, the updater acquires complete bytes when not already cached—even when a task supplies `InstallerSha256`—and verifies the declared hash against the downloaded bytes, rejecting any mismatch. Opt into `CachedOnly` to avoid acquiring a new installer file; without a complete cache entry, `CachedOnly` requires a supplied hash and leaves it unverified without signature observation or installer parsing. `SkipInstallerAnalysis` suppresses parsing while still allowing acquisition and hashing. See [installer cache and ownership](../task/state-version-cache.md#reuse-downloaded-installers).

The updater also has an explicit service-backed partial-analysis mode. It is not the ordinary task submission path, and remote partial metadata does not verify the whole-file hash. Do not register partial bytes as a complete installer.

Full analysis extracts only the first authored `NestedInstallerFiles` path for a non-portable ZIP route. It does not expand ZIPs for portable metadata. For known installer families, a definitive type mismatch throws. Incomplete metadata can warn and preserve existing values. Generic `exe` parsing is best effort.

Parser metadata refreshes these fields when the task did not override them (note that overriding either `ProductCode` or `AppsAndFeaturesEntries` in a task entry treats the entire ARP pair as task-owned and skips automatic ARP rebuilding):

- installer `ProductCode` and `AppsAndFeaturesEntries` through the unified `WinGetArpPipeline` when family confidence is high, slice selection succeeds, and the parser proves a visible `Product` ARP owner:
  - existing `ProductCode` is updated (and hoisted to installer level when all visible entries share one code), while `RandomPerInstall` installers remove stale `ProductCode` values; absent `ProductCode` and `UpgradeCode` are never auto-added
  - cross-family visible ARP (such as a hidden MSI registering a custom `exe` key) automatically materializes `AppsAndFeaturesEntries[0].InstallerType: exe` and strips stale MSI `UpgradeCode` values
  - `DisplayName` and `Publisher` are evaluated against all final locale manifests after locale updates and retained only when normalized values differ
  - `DisplayVersion` is compared with `PackageVersion` via `WinGetVersion` normalization; when absent in the previous manifest but normalized-different, the pipeline retains `AppsAndFeaturesEntries[].DisplayVersion` and logs a warning
- `InstallationMetadata.DefaultInstallLocation`
- MSIX/AppX identity, signature, minimum OS, platform, and capability fields
- an existing non-package `MinimumOSVersion` when the parser proves it

Keep authored scope, dependencies, associations, and locale identity separate from parser refreshes. The final model still follows the shared [Apps & Features](../../../author-winget-manifest/references/manifest/apps-and-features.md) and [elevation](../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md#elevationrequirement) cleanup rules.

The parser does not add every absent optional field (for example, `ProductCode`, `UpgradeCode`, `Scope`, or `Dependencies`). Author the desired manifest shape first. Subsequent task runs keep parser-owned fields current.

## Release date

`CurrentState.ReleaseTime` is formatted as `yyyy-MM-dd` and copied to every installer entry unless that entry supplies `ReleaseDate`. If neither source is available, the downloader may use a valid installer `Last-Modified` header. Task scripts must not duplicate this fallback by assigning that header to `CurrentState.ReleaseTime`.

```powershell
$Context.CurrentState.ReleaseTime = $Release.published_at.ToUniversalTime()
```

## Locale entries

Each locale entry has this contract:

```powershell
[ordered]@{
  Locale = 'en-US'       # optional
  Key    = 'ReleaseNotes'
  Value  = $ReleaseNotes
}
```

- `Key` and `Value` are required. `Locale` is optional.
- With `Locale`, the entry applies to the existing documents matching the supplied locale or locale list. It does not create locale manifests. Use the authored locale spelling.
- Without `Locale`, the entry is applied to every locale document. Use this only for genuinely shared keys valid on every affected schema. An invalid key raises an error.
- A scalar or collection replaces the field after schema validation.
- `$null` removes the field.
- A scriptblock transforms each existing value and receives that value through the pipeline.

Targeted release notes:

```powershell
$Context.CurrentState.Locale += [ordered]@{
  Locale = 'en-US'
  Key    = 'ReleaseNotes'
  Value  = $HtmlNodes | Get-TextContent | Format-Text
}
```

Targeted release-notes URL:

```powershell
$Context.CurrentState.Locale += [ordered]@{
  Locale = 'en-US'
  Key    = 'ReleaseNotesUrl'
  Value  = $Release.html_url
}
```

Shared release-notes URL:

```powershell
$Context.CurrentState.Locale += [ordered]@{
  Key   = 'ReleaseNotesUrl'
  Value = $Release.html_url
}
```

Transform an existing field during an intentional identifier migration:

```powershell
$Context.CurrentState.Locale += [ordered]@{
  Locale = 'en-US'
  Key    = 'PackageName'
  Value  = { $_ -replace '2025', '2026' }
}
```

Before applying locale entries, the updater removes old `ReleaseNotes`. A task must provide notes for the new release or leave them absent. It updates an existing copyright year, normalizes tags, and keeps `Moniker` only in the default locale. Installer parser names and publishers never overwrite locale `PackageName` or `Publisher`.

A literal value that fails the field schema is discarded with a warning. Invalid keys or missing entry properties fail the update, and scriptblock results must still survive final validation. Follow the [release-text guidance](../../../author-winget-manifest/references/locale/content-and-resources.md#format-the-release-text) and avoid truncating notes inside a task.

## Post-processing

After projection, the manifest pipeline optimizes, serializes, and validates the logical set. Follow [manifest formatting and validation](../../../author-winget-manifest/references/manifest/formatting-and-validation.md) for field placement and headers; do not recreate those rules in `Script.ps1`.

For packages already in the reference repository, [existing-package PR updates](../../../author-winget-manifest/references/submission/existing-packages.md) can reuse a trusted unmerged version with `WinGetExistingPackageAction: UpdatePullRequest`. The default remains normal new-PR submission. A PR can add one version and remove one older published version, but cannot modify unrelated published files.
