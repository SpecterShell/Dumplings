param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'Setup' } -Label 'Windows x64 NSIS installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $Sections = $Release.body -split '(?s)<details>\s*<summary>中文</summary>'

      $EnLines = [System.Collections.Generic.List[string]]::new()
      $Skip = $false
      foreach ($Line in ($Sections[0] -split "`r?`n")) {
        if ($Line -match '^#\s+ResumeForge\b' -or $Line -match '^\*\*Quick download:\*\*') { continue }
        if ($Line -match '^##\s+Download\s*$') { $Skip = $true; continue }
        if ($Skip -and $Line -match '^##\s+') { $Skip = $false }
        if (-not $Skip) { $EnLines.Add($Line) }
      }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = ($EnLines -join "`n") | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }

      if ($Release.body -match '(?s)<details>\s*<summary>中文</summary>(.*?)</details>') {
        $ZhLines = [System.Collections.Generic.List[string]]::new()
        $Skip = $false
        foreach ($Line in ($Matches[1] -split "`r?`n")) {
          if ($Line -match '^#\s+ResumeForge\b' -or $Line -match '^\*\*快速下载[：:]\*\*') { continue }
          if ($Line -match '^##\s+下载\s*$') { $Skip = $true; continue }
          if ($Skip -and $Line -match '^##\s+') { $Skip = $false }
          if (-not $Skip) { $ZhLines.Add($Line) }
        }
        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = ($ZhLines -join "`n") | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        }
        # ReleaseNotesUrl (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotesUrl'
          Value  = $Release.html_url
        }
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
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
