param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl1st -Uri 'https://meeting.zoho.com/rooms?os=windows' -Method GET -UserAgent $DumplingsBrowserUserAgent
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-RestMethod -Uri (Join-Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl 'latest.yml') | ConvertFrom-Yaml

    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object2.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
