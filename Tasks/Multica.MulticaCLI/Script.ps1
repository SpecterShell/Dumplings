param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/multica-ai/multica/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name.Contains('amd64') -and $_.name -match 'cli' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'arm64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name.Contains('arm64') -and $_.name -match 'cli' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $Body = $Object1.body -replace '(?m)^([*-]\s+)[0-9a-f]{40}\s+', '$1'
      $ReleaseNotes = $Body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      if ($ReleaseNotes.Length -gt 10000) {
        $FilteredLines = $Body -split '\r?\n' | Where-Object { $_ -notmatch '^[*-]\s+' -or $_ -match '\b(?:feat|fix|perf)(?:\([^)]+\))?:' }
        $ReleaseNotes = ($FilteredLines -join "`n") | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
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
      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotes)) {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }
      }
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  if (-not ($TaskUpdate.CandidateState.Locale | Where-Object { $_.Key -eq 'ReleaseNotes' })) {
    $null = Register-DumplingsTaskIce -Context $Context -GitHubRelease $Object1 -CurrentState $TaskUpdate.CandidateState
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
