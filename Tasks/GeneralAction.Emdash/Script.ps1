param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/generalaction/emdash/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$MsiAsset = $Object1.assets.Where({ $_.name.EndsWith('msi') -and $_.name.Contains('x64') }, 'First')[0]
if ($MsiAsset) {
  $Context.CurrentState.Installer += [ordered]@{
    Architecture  = 'x64'
    InstallerType = 'wix'
    InstallerUrl  = $MsiAsset.browser_download_url | ConvertTo-UnescapedUri
  }
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $null = Register-DumplingsTaskIce -Context $Context -GitHubRelease $Object1 -CurrentState $TaskUpdate.CandidateState
}
$SubmissionOptions = [ordered]@{}
if (-not $MsiAsset -and $Context.CurrentState.Version -eq '1.2.21') {
  $SubmissionOptions['WinGetPruneUnmatchedInstallers'] = $true
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -SubmissionOptions $SubmissionOptions
