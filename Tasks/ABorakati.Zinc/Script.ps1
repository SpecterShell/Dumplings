param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Setup = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 setup' -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'setup' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = $Setup.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotes = $ReleaseNotesDocument | Get-TextContent | Format-Text
      if ($ReleaseNotes.Length -gt 10000) {
        foreach ($SkipPattern in @('^\s*Contributors\s*$', '^\s*(Fixed|Contributors)\s*$')) {
          $Skip = $false
          $SkippedHeadingLevel = 0
          $Nodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
            if ($Node.Name -match '^h([1-6])$') {
              $Level = [int]$Matches[1]
              if (-not $Skip -or $Level -le $SkippedHeadingLevel) {
                $Skip = $Node.InnerText -match $SkipPattern
                if ($Skip) { $SkippedHeadingLevel = $Level }
              }
            }
            if (-not $Skip) { $Node }
          }
          $ReleaseNotes = $Nodes | Get-TextContent | Format-Text
          if ($ReleaseNotes.Length -le 10000) { break }
        }
      }
      if ($ReleaseNotes.Length -gt 10000) {
        $Kept = [System.Collections.Generic.List[string]]::new()
        $Len = 0
        foreach ($Line in ($ReleaseNotes -split '\r?\n')) {
          if ($Len + $Line.Length + 1 -gt 10000) { break }
          $Kept.Add($Line)
          $Len += $Line.Length + 1
        }
        $ReleaseNotes = ($Kept -join "`n").Trim()
      }
      # ReleaseNotes (en-GB)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-GB'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes in the GitHub body.'
    }

    # ReleaseNotesUrl (en-GB)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-GB'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
