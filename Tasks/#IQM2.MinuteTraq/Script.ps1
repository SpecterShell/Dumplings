param($Context)

$OldReleasesPath = Join-Path $PSScriptRoot 'Releases.yaml'
if (Test-Path -Path $OldReleasesPath) {
  $OldReleases = Get-Content -Path $OldReleasesPath -Raw | ConvertFrom-Yaml -Ordered
} else {
  $OldReleases = [ordered]@{}
}
Publish-DumplingsTaskExport -Key 'MinuteTraq' -Value $OldReleases

# https://github.com/Hollow667/Site-Subdomains/blob/master/Domains/iqm2.com
$Object1 = Invoke-RestMethod -Uri 'https://alamancecountync.iqm2.com/MinuteTraqService/Data_1_0.asmx' -Method Post -Body @'
<?xml version="1.0" encoding="utf-8"?>
<soap12:Envelope xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:soap12="http://www.w3.org/2003/05/soap-envelope">
  <soap12:Body>
    <GetClientUpdateInfo xmlns="http://tempuri.org/MinuteTraqService/Data_1_0" />
  </soap12:Body>
</soap12:Envelope>
'@ -ContentType 'application/soap+xml; charset=utf-8'
$Object2 = $Object1.Envelope.Body.GetClientUpdateInfoResponse.GetClientUpdateInfoResult.MinuteTraqUpdate

# Version
$Context.CurrentState.Version = $Object2.VersionNum

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('.')[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.DownloadURL
}

$HistoryUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
switch -Regex ($HistoryUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.VersionDate | Get-Date -Format 'yyyy-MM-dd'

    $OldReleases[$Context.CurrentState.Version] = [ordered]@{
      ReleaseTime = $Context.CurrentState.ReleaseTime
    }
    if ($Global:DumplingsPreference.Contains('EnableWrite') -and $Global:DumplingsPreference.EnableWrite) {
      $OldReleases | ConvertTo-Yaml -OutFile $OldReleasesPath -Force
    }
  }
  'New' {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  { $_ -match 'Changed' -and $_ -notmatch 'Updated|Rollbacked' } {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
    if (-not $OldReleases.Contains($Context.CurrentState.Version)) {
      Send-DumplingsTaskMessage -Context $Context -FollowLog
    }
  }
  { $_ -match 'Rollbacked' -and -not $OldReleases.Contains($Context.CurrentState.Version) } {
    Show-DumplingsTaskState -Context $Context
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
}

Publish-DumplingsTaskExport -Key 'MinuteTraq' -Value $OldReleases