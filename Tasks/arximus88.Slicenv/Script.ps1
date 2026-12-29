param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Setup = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 setup' -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'setup' -and $_.name -match 'x86_64' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Setup.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $Document = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $Nodes = for ($Node = $Document.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $Level = [int]$Matches[1]
          if (-not $Skip -or $Level -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '^\s*(Downloads?|Install|Installation|Hash(?:es)?|Checksums?|SHA-256)\s*$'
            if ($Skip) { $SkippedHeadingLevel = $Level }
          }
        }
        if (-not $Skip) { $Node }
      }
      $ReleaseNotes = $Nodes | Get-TextContent | Format-Text
      if ($ReleaseNotes.Length -gt 10000) {
        $Skip = $false
        $SkippedHeadingLevel = 0
        $CompactNodes = for ($Node = $Document.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h([1-6])$') {
            $Level = [int]$Matches[1]
            if (-not $Skip -or $Level -le $SkippedHeadingLevel) {
              $Skip = ($Node.InnerText -match '^\s*(Downloads?|Install|Installation|Hash(?:es)?|Checksums?|SHA-256)\s*$') -or ($Level -eq 3 -and $Node.InnerText -notmatch '^\s*Highlights\s*$')
              if ($Skip) { $SkippedHeadingLevel = $Level }
            }
          }
          if (-not $Skip) { $Node }
        }
        $ReleaseNotes = $CompactNodes | Get-TextContent | Format-Text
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
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes in the GitHub body.'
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
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
