param($Context)

$Prefix = 'https://d3h2k7ug3o5pb3.cloudfront.net/rp-desktop/'

$Object1 = Invoke-RestMethod -Uri "${Prefix}latest.yml" | ConvertFrom-Yaml

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.files[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    try {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object1.releaseDate | Get-Date -AsUTC
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated|Rollbacked' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated|Rollbacked' {
    Submit-DumplingsTaskManifest -Context $Context
  }
}
