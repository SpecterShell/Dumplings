param($Context)

$Object1 = Invoke-GitHubApi -Uri "https://api.github.com/repos/MetaCubeX/mihomo/releases/latest"

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'windows' -and $_.name.Contains('-386') -and $_.name -notmatch '\W+go\d+\W+' -and $_.name -notmatch 'compatible' -and $_.name -notmatch '-v\d-' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'windows' -and $_.name.Contains('amd64') -and $_.name -notmatch '\W+go\d+\W+' -and $_.name -notmatch 'compatible' -and $_.name -notmatch '-v\d-' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.zip') -and $_.name -match 'windows' -and $_.name.Contains('arm64') -and $_.name -notmatch '\W+go\d+\W+' -and $_.name -notmatch 'compatible' -and $_.name -notmatch '-v\d-' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $null = Register-DumplingsTaskIce -Context $Context -GitHubRelease $Object1 -CurrentState $TaskUpdate.CandidateState
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
