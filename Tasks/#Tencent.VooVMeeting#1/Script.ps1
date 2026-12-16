param($Context)

$OldReleasesPath = Join-Path $PSScriptRoot 'Releases.yaml'
if (Test-Path -Path $OldReleasesPath) {
  $OldReleases = Get-Content -Path $OldReleasesPath -Raw | ConvertFrom-Yaml -Ordered
} else {
  $OldReleases = [ordered]@{}
}
Publish-DumplingsTaskExport -Key 'VooVMeeting1' -Value $OldReleases

# x86
$Object1 = Invoke-RestMethod -Uri 'https://voovmeeting.com/web-service/query-download-info?q=[{"package-type":"app","channel":"1410000197","platform":"windows","decorators":["intl"]}]&nonce=AAAAAAAAAAAAAAAA'
# x64
# $Object2 = Invoke-RestMethod -Uri 'https://voovmeeting.com/web-service/query-download-info?q=[{"package-type":"app","channel":"1410000197","platform":"windows","decorators":["intl"],"arch":"x86_64"}]&nonce=AAAAAAAAAAAAAAAA'

# if ($Object1.'info-list'[0].version -ne $Object2.'info-list'[0].version) {
#   Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: $($Object1.'info-list'[0].version), x64: $($Object2.'info-list'[0].version)"
#   return
# }

# Version
$Context.CurrentState.Version = $Object1.'info-list'[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $InstallerUrl = $Object1.'info-list'[0].url.Replace('.officialwebsite', '')
}
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x64'
#   InstallerUrl = $InstallerUrlX64 = $Object2.'info-list'[0].url.Replace('.officialwebsite', '')
# }

$HistoryUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
switch -Regex ($HistoryUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    try {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object1.'info-list'[0].'sub-date' | Get-Date -Format 'yyyy-MM-dd'
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    $OldReleases[$Context.CurrentState.Version] = [ordered]@{
      InstallerUrl = $InstallerUrl
      # InstallerUrlX64 = $InstallerUrlX64
      ReleaseTime  = $Context.CurrentState.ReleaseTime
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

Publish-DumplingsTaskExport -Key 'VooVMeeting1' -Value $OldReleases