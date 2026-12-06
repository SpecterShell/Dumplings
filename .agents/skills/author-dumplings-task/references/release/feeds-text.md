# Feed and line-oriented release notes

See the [task example index](../example-index.md) for current implementations of these patterns.

## Sparkle release metadata

After discovery supplies the required version and URL, use the selected appcast item's optional metadata. The Sparkle provider normalizes date, notes URL, and description to `Published` or `Updated`, `ReleaseNotesUrl`, and `Description`. Direct XML callers may instead see `pubDate`, `releaseNotesLink`, and `description`. `FlorianHeidenreich.Mp3tag` uses the normalized publication date and reads a separate HTML changelog. `Amazon.WorkspacesClient` shows a publisher-specific date format.

If a link needs another HTTP request, use a separate optional block. Set a verified human-facing fallback or clear the old link before the request, as described in [clear stale release fields](workflow.md#clear-stale-release-fields).

## Line-oriented release notes

Use a reader for structured notes with version delimiters. [`Read-ResponseContent`](../../../use-dumplings-functions/references/networking.md#read-responsecontent) handles decoding before `StringReader` walks the text. Here `$Candidate` is the update's `CandidateState`:

```powershell
try {
  $Text = Invoke-WebRequest -Uri $ReleaseNotesUrl | Read-ResponseContent
  $Reader = [IO.StringReader]::new($Text)
  try {
    $FoundVersion = $false
    while ($Reader.Peek() -ne -1) {
      $Line = $Reader.ReadLine()
      if ($Line -eq "Version $($Candidate.RealVersion ?? $Candidate.Version)") {
        $FoundVersion = $true
        break
      }
    }

    if ($FoundVersion) {
      $Notes = [Collections.Generic.List[string]]::new()
      while ($Reader.Peek() -ne -1) {
        $Line = $Reader.ReadLine()
        if ($Line -match '^Version \d+(?:\.\d+)+$') { break }
        $Notes.Add($Line)
      }

      $Candidate.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Notes | Format-Text
      }
    }
  } finally {
    $Reader.Dispose()
  }
} catch {
  Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
}
```

Use `StreamReader` directly when the stream's encoding is known or safely detected. `Cjwdev.ADAccountResetTool/Ice.ps1` reads a response stream for an exact deferred target. `FlorianHeidenreich.Mp3tag` reads decoded HTML text with `StringReader`, and `Bazwise.FolderSizeExplorer` reads extracted notes.
