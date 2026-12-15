param($Context)

$Object1 = Invoke-GitHubApi -Uri "https://api.github.com/repos/Azure/bicep/releases/latest"

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'portable'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name -notmatch 'setup' -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'portable'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name -notmatch 'setup' -and $_.name.Contains('arm64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name -match 'setup' -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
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
