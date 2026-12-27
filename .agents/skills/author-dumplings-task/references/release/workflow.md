# Release metadata workflow

## Failure boundary and ordering

`ReleaseTime`, `ReleaseNotes`, and `ReleaseNotesUrl` improve a manifest but do not determine whether the installer update is valid. Handle each optional source in its own `try`/`catch`, log failures as warnings, and continue with the update. Several fields obtained from one response may share one block. Data fetched from another endpoint belongs in another block.

Version, `RealVersion`, installer URLs, installer downloading, and required installer parsing are not optional. Keep them outside recoverable `try`/`catch` blocks so a failure stops the task. A `try`/`finally` used only for disposing a stream or extraction directory is safe because it does not suppress the error.

Inside a recoverable catch, pass the original error to `Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_`. Use `-Message 'Could not read the release notes'` when the operation would otherwise be unclear. The command uses the normal task log and notification settings. Add `-Verbose` when debugging to see the source location and script stack without including them in notifications.

When `$Update.NeedsMetadata` is true, use this order:

1. Parse optional metadata already available from the discovery source, such as `ReleaseTime`, in a source-specific `try`/`catch`.
2. Download and parse required installer evidence, including `RealVersion`, without a catch that converts failure into a warning.
3. Fetch and parse every additional optional source in its own `try`/`catch`.
4. Complete the decision only after the required installer work succeeds.

`ADInstruments.LabChart.DeviceEnabler.BloodFlowMeter` uses this order. Its provider object supplies the release date, the MSI supplies `RealVersion`, and a [deferred lookup](../task/state-version-cache.md#model-the-current-state) handles the support page.

## Canonical change branch

```powershell
$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  $Candidate = $Update.CandidateState
  try {
    $Candidate.ReleaseTime = $Release.published_at.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -Message 'Could not read the release date' -ErrorRecord $_
  }

  # Required installer evidence must fail the task when it cannot be read.
  $Url = $Candidate.Installer[0].InstallerUrl
  $Context.InstallerFiles[$Url] = $InstallerFile = Get-TempFile -Uri $Url
  Import-DumplingsPlugin 'Installer.MSI'
  $Candidate.RealVersion = Read-ProductVersionFromMsi -Path $InstallerFile

  # Use a verified human-facing fallback, or null if none is available.
  $Candidate.Locale += [ordered]@{ Locale = 'en-US'; Key = 'ReleaseNotesUrl'; Value = $FallbackReleaseNotesUrl }

  try {
    $Document = Invoke-WebRequest -Uri $ReleaseNotesPage | ConvertFrom-Html
    $LinkText = "Release Notes for $($Candidate.RealVersion)"
    $Link = $Document.SelectSingleNode("//a[normalize-space(.)='$LinkText']")
    if ($Link) {
      $Candidate.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = Join-Uri $ReleaseNotesPage $Link.Attributes['href'].Value
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
```

This example assumes discovery populated a candidate and supplied a GitHub-shaped response plus a separate support page. When only `RealVersion` is needed, use `Read-ProductVersionFromMsi`, `Read-ProductVersionFromInno`, or `Read-ProductVersionFromExe` directly without extra `IsNullOrWhiteSpace` throw boilerplate; use an aggregate parser when multiple fields are needed from the same file. Verify the support page's actual version marker before copying its URL. When the source already proves `RealVersion` or when `Version` is sufficient, omit the required installer parse.

## Release time

Assign optional `ReleaseTime` only during enrichment, skipping it on an unchanged poll. Parse the date from the discovery response without requesting the same source again:

```powershell
try {
  $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()
} catch {
  Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
}
```

If the release date requires another endpoint, fetch and parse that endpoint in a separate block. Do not include later release-note requests in the same block. Preserve source precision when practical. Manifest generation formats the value as `yyyy-MM-dd`.

Set `ReleaseTime` from evidence attributable to the release, such as a release API timestamp, appcast publication date, or versioned changelog. Do not copy the installer's `Last-Modified` into it. The updater owns the [date fallback](../manifest/update-contract.md#release-date); [release date evidence](../../../author-winget-manifest/references/package/release-date.md) explains source priority.

## Clear stale release fields

Manifest updating removes old `ReleaseNotes` before applying locale entries, but an existing `ReleaseNotesUrl` remains unless the task explicitly removes it. Before fallible parsing, assign either a trustworthy general release-notes URL or `$null`. Prefer a fallback URL when the publisher maintains a changelog page that remains useful even without a version anchor. Use `$null` when no such page exists.

Use a human-facing release or changelog URL. Machine feeds can supply the notes text but are not the public link. See the [canonical release-note fields](../../../author-winget-manifest/references/locale/content-and-resources.md).

When a version-specific `ReleaseNotesUrl` may be inaccessible or absent, emit a fallback `ReleaseNotesUrl` block first (such as the general changelog page or GitHub release `html_url`), then overwrite it if the version-specific page or anchor is found. You can assign the fallback URL inline inside the `try` block (as in `R-Tools.R-Studio`):

```powershell
try {
  # ReleaseNotesUrl (en-US)
  $Update.CandidateState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = $ReleaseNotesUrl = 'https://github.com/anthropics/claude-code/blob/HEAD/CHANGELOG.md'
  }

  $ReleaseNotesObject = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/anthropics/claude-code/HEAD/CHANGELOG.md' | Convert-MarkdownToHtml
  $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode("/h2[contains(text(), '$($Update.CandidateState.Version)')]")
  if ($ReleaseNotesTitleNode) {
    $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
    # ReleaseNotes (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
    }
    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl + '#' + ($ReleaseNotesTitleNode.InnerText -creplace '[^a-zA-Z0-9\-\s]+', '' -creplace '\s+', '-').ToLower()
    }
  }
} catch {
  Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
}
```

The first entry prevents a URL from the previous version surviving when the request or parser fails. Add a version-specific replacement only after confirming that it belongs to the current desktop release. Use the exact locale of the existing locale manifest. A fallback must point to the package's current desktop changelog or release-notes page; avoid generic support pages.

## Preview Ice metadata without installer downloads

For `StateFormat: 2` tasks with `Ice` configured, preview extracted `ReleaseNotes`, `ReleaseNotesUrl`, `ReleaseTime`, and WinGet schema limits (`ReleaseNotes` 10,000 chars, `ReleaseNotesUrl` 2,048 chars) without executing `Script.ps1` or downloading installers:

```powershell
.\Utilities\Testing\Test-TaskMetadataPreview.ps1 -Name Vendor.Package -PackageVersion 1.2.3
```

Pass `-AsJson` for machine-readable output, or `-OfflineOnly -Response $Release` to test built-in `GitHubReleaseBody` extraction strictly offline. Note that custom `Ice.ps1` and `TaskDependency` handlers run as trusted local PowerShell code and are not network-sandboxed.

See [Task example index](../example-index.md) for current release-metadata implementations.
