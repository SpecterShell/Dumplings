param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$SetupAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('-windows-x86_64-winget.zip') } -Label 'Windows x64 winget portable archive'
$Context.CurrentState.Installer += [ordered]@{
  Architecture                = 'x64'
  InstallerType               = 'zip'
  NestedInstallerType         = 'portable'
  ArchiveBinariesDependOnPath = $true
  InstallerUrl                = $SetupAsset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }

    # ReleaseNotesUrl (uk-UA)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'uk-UA'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }

    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Nodes = @($ReleaseNotesDocument.ChildNodes)
      # The body repeats itself in Ukrainian after the "Українською" heading; the nodes before it are the English notes.
      $BoundaryIndex = -1
      for ($i = 0; $i -lt $Nodes.Count; $i++) {
        if ($Nodes[$i].Name -match '^h([1-6])$' -and $Nodes[$i].InnerText -match '^\s*Українською\s*$') { $BoundaryIndex = $i; break }
      }
      $Skip = $false
      $SkippedHeadingLevel = 0
      $EnglishNodes = [System.Collections.Generic.List[object]]::new()
      $UkrainianNodes = [System.Collections.Generic.List[object]]::new()
      for ($i = 0; $i -lt $Nodes.Count; $i++) {
        $Node = $Nodes[$i]
        if ($Node.Name -eq 'hr') { continue }
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '^\s*(Downloads?|Завантаження|Hash(?:es)?|Checksums?|SHA-256|Licen[cs]e|Ліцензія)\s*(?:·.*)?$'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
          if ($i -eq $BoundaryIndex) { $Skip = $false; continue }
        }
        if ($Skip) { continue }
        if ($i -lt $BoundaryIndex -and $Node.InnerText -notmatch '[\u0400-\u04FF]') { $EnglishNodes.Add($Node) } else { $UkrainianNodes.Add($Node) }
      }

      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $EnglishNodes | Get-TextContent | Format-Text
      }

      # ReleaseNotes (uk-UA)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'uk-UA'
        Key    = 'ReleaseNotes'
        Value  = $UkrainianNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No release body for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
