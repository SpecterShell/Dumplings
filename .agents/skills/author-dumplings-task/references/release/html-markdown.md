# HTML, Markdown, and Git-hosted release notes

See the [task example index](../example-index.md) for current implementations of these patterns.

## HTML release notes

Fetch an optional release-notes page only during enrichment. Each example writes to `$Candidate`, the checked update's `CandidateState`. Keep the request and parsing of that response in one guarded block:

```powershell
try {
  $Document = Invoke-WebRequest -Uri $ReleaseNotesPage | ConvertFrom-Html
  $Heading = $Document.SelectSingleNode("//h3[normalize-space(.)='Version $($Candidate.RealVersion ?? $Candidate.Version)']")
  if ($Heading) {
    $Nodes = for ($Node = $Heading.NextSibling; $Node -and $Node.Name -ne 'h3'; $Node = $Node.NextSibling) { $Node }

    $Candidate.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Nodes | Get-TextContent | Format-Text
    }
  } else {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Candidate.Version)"
  }
} catch {
  Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
}
```

`HP.HPCMSL` collects siblings until the next version heading. `Amazon.AppStream` extracts cells from a matching row. `RawTherapee.RawTherapee` uses an explicit heading-range stop condition. Use the source's actual title or a boundary-aware matcher so `1.2` cannot match `1.20`.

## PowerHTML extraction patterns

Use [PowerHTML XPath selection](../../../use-dumplings-functions/references/external-modules.md) and the shared [text helpers](../../../use-dumplings-functions/references/content-data.md#get-textcontent) (including `ConvertTo-UnorderedList` when formatting list arrays). Select the smallest node or bounded collection for the release before formatting.

- Avoid `foreach` over `$ReleaseNotesDocument` or `$ReleaseNotesDocument.ChildNodes` (it allocates an extra array wrapper and can lose `#text` nodes). Walk sibling chains with `for ($Node = ...; $Node; $Node = $Node.NextSibling)` instead.
- Prefer `$Document.SelectSingleNode(...)` (as in `HP.HPCMSL`) over `$Document.SelectNodes('//h2')` when locating a specific heading or section boundary.

When one release is represented by a container, select its content child. This is the pattern used by `1MHz.Knotes`:

```powershell
try {
  $ReleaseNotesDocument = Invoke-WebRequest -Uri $ReleaseNotesPage | ConvertFrom-Html
  $ReleaseNotesNode = $ReleaseNotesDocument.SelectSingleNode("//article[normalize-space(./div[1]/h2)='Version $($Candidate.RealVersion ?? $Candidate.Version)']")
  if ($ReleaseNotesNode) {
    $ReleaseNotes = $ReleaseNotesNode.SelectSingleNode('./div[2]') | Get-TextContent | Format-Text
    $Candidate.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes
    }
  } else {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Candidate.Version)"
  }
} catch {
  Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
}
```

When a heading starts a release, collect siblings only through the next release boundary, as in the [first example](#html-release-notes). `AceBIT.PasswordDepot.18` and `Anthropic.ClaudeCode` use this shape.

If the selected release is known to continue to the end of its parent, XPath can return all following siblings directly. `7zip.7zip` and `ADInstruments.LabChart` use this shorter form:

```powershell
try {
  $ReleaseNotesDocument = Invoke-WebRequest -Uri $ReleaseNotesPage | ConvertFrom-Html
  $ReleaseNotesTitleNode = $ReleaseNotesDocument.SelectSingleNode("//h2[normalize-space(.)='Version $($Candidate.RealVersion ?? $Candidate.Version)']")
  if ($ReleaseNotesTitleNode) {
    $Candidate.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
    }
  }
} catch {
  Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
}
```

Do not use an unbounded `following-sibling` query when later releases or page sections share the same parent. Use the loop form with an explicit stop condition instead.

Interleaved bilingual release bodies may place a language marker before the element that contains that language's list. HtmlAgilityPack also exposes indentation as `#text` siblings. Keep a skip flag set across whitespace text nodes and clear it only after the next substantive element. Otherwise the whitespace consumes the flag and the unwanted list leaks into the selected locale.

```powershell
$SkipNextElement = $false
$ReleaseNotesNodes = [System.Collections.Generic.List[object]]::new()
for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) {
  if ($Node.Name -eq '#text' -and [string]::IsNullOrWhiteSpace($Node.InnerText)) { continue }
  $NodeText = $Node | Get-TextContent | Format-Text
  if ($NodeText -eq '中文 · 新增') { $SkipNextElement = $true; continue }
  if ($SkipNextElement) { $SkipNextElement = $false; continue }
  $ReleaseNotesNodes.Add($Node)
}
```

Match the exact publisher marker and stop boundary. If the node after the marker is not the expected list or section element, warn and omit the locale so unrelated content is not skipped.

Convert Markdown with [`Convert-MarkdownToHtml`](../../../use-dumplings-functions/references/content-data.md#convert-markdowntohtml), then apply the same node boundaries. Use `-Extensions` for options such as `hardlinebreak` when the source treats single newlines as line breaks:

```powershell
try {
  $Markdown = Invoke-RestMethod -Uri $ReleaseNotesSource
  $ReleaseNotesDocument = $Markdown | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
  $ReleaseNotesTitleNode = $ReleaseNotesDocument.SelectSingleNode('./h2[1]')
  if ($ReleaseNotesTitleNode) {
    $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'hr'; $Node = $Node.NextSibling) { $Node }
    $Candidate.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
    }
  }
} catch {
  Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
}
```

Review the converted text against the [release-text cleanup rules](../../../author-winget-manifest/references/locale/content-and-resources.md#format-the-release-text) before assigning `ReleaseNotes`, including removal of decorative asterisks and superscript markers.

## Skip download and hash sections

Follow the manifest-authoring [release-text rules](../../../author-winget-manifest/references/locale/content-and-resources.md#format-the-release-text). Exclude complete download and hash/checksum sections before calling `Get-TextContent`, including their headings, asset links, tables, and verification instructions. Keep genuine change entries about download or hashing features.

Use a persistent `$Skip` flag while walking the selected release or locale's sibling nodes. Set it at an unwanted heading and keep it set through that section's contents and deeper subheadings. Reconsider it only at the next heading of the same or a higher level, so later changes remain included. Reset the flag for each locale. Stop at the next release or language boundary when the document contains several.

The GitHub example below also excludes a standalone SHA-256 table. Match the actual source headings and table structure; avoid copying its patterns blindly. A checksum table may appear without a heading, and download sections may contain lists, code blocks, or nested containers. Filter those observed structures explicitly. See the [release-body filtering examples](../example-index.md#release-metadata-patterns) for current `$Skip` implementations.

If the filtered text is empty, omit `ReleaseNotes` and try the release-history fallback. Preserve the remaining text verbatim after conversion.

## Git-hosted release metadata

For GitHub, GitLab, Gitea, Codeberg, Bitbucket, Gitee, or GitCode releases, use the release publication time and the notes for the exact selected release. When the release body is empty, boilerplate, or download-only, fall back to a current changelog or the desktop application's official release-notes page.

`Anthropic.ClaudeCode` is the concrete fallback example. Its release discovery does not rely on a useful GitHub release body. The task assigns the repository's general `CHANGELOG.md` URL, downloads the raw changelog, converts it with `Convert-MarkdownToHtml`, selects the current version heading, and replaces the fallback URL with that heading's anchor. A failed request still leaves the general changelog URL so a URL from the previous version is never retained.

GitHub release bodies treat hard line breaks as meaningful. Check `Test-HasMeaningfulReleaseBody -Body $Release.body` and always include an `else` branch logging a warning via `Write-DumplingsTaskLog -Context $Context -Level Warning`. Convert to nodes, walk with `NextSibling`, skip unwanted sections, and format the selected changes. Always emit `ReleaseNotesUrl` (outside the `if` body check, with explicit `Locale` matching the manifest) even when the release body has no meaningful notes, unless the release page itself is invalid:

```powershell
try {
  # ReleaseTime
  $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

  if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
    $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
    $Skip = $false
    $SkippedHeadingLevel = 0
    $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
      if ($Node.Name -match '^h([1-6])$') {
        $HeadingLevel = [int]$Matches[1]
        if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
          $Skip = $Node.InnerText -match '^\s*(Downloads?|Hash(?:es)?|Checksums?|SHA-256|下载|校验和)\s*$'
          if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
        }
      }
      if (-not $Skip -and -not ($Node.Name -eq 'table' -and $Node.InnerText -match 'SHA-256')) { $Node }
    }
    # ReleaseNotes (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
    }
  } else {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
  }

  # ReleaseNotesUrl (en-US)
  $Update.CandidateState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = $Release.html_url
  }
} catch {
  Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
}
```

Keep unrelated mobile or platform announcements outside the selected nodes as well.
