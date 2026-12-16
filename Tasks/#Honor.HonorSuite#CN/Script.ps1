param($Context)

$OldReleasesPath = Join-Path $PSScriptRoot 'Releases.yaml'
if (Test-Path -Path $OldReleasesPath) {
  $OldReleases = Get-Content -Path $OldReleasesPath -Raw | ConvertFrom-Yaml -Ordered
} else {
  $OldReleases = [ordered]@{}
}
Publish-DumplingsTaskExport -Key 'HonorSuiteCN' -Value $OldReleases

$Object1 = Invoke-RestMethod -Uri 'https://update.platform.hihonorcloud.com/sp_dashboard_global/UrlCommand/CheckNewVersion.aspx' -Method Post -Body @"
<?xml version="1.0" encoding="utf-8"?>
<root>
  <rule name="DashBoard">$($Context.Status.Contains('New') ? '11.0.0.702' : $Context.LastState.Version)</rule>
  <rule name="Region">China</rule>
</root>
"@
$Prefix = $Object1.SelectSingleNode('/root/components/component[last()]').url + 'full/'
$Object2 = Invoke-WebRequest -Uri "${Prefix}filelist.xml" | Read-ResponseContent | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = [regex]::Match(
  $Object1.SelectSingleNode('/root/components/component[last()]').version,
  '(\d+(?:\.\d+){3,})'
).Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object2.root.files.file[1].spath | ConvertTo-Https
}

$HistoryUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
switch -Regex ($HistoryUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.SelectSingleNode('/root/components/component[last()]').createtime | Get-Date -AsUTC

    $Object3 = Invoke-WebRequest -Uri "${Prefix}changelog.xml" | Read-ResponseContent | ConvertFrom-Xml
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes = $Object3.root.language.Where({ $_.code -eq '1033' }, 'First')[0].features.feature | Format-Text
    }
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesCN = $Object3.root.language.Where({ $_.code -eq '2052' }, 'First')[0].features.feature | Format-Text
    }

    $OldReleases[$Context.CurrentState.Version] = [ordered]@{
      ReleaseNotes   = $ReleaseNotes
      ReleaseNotesCN = $ReleaseNotesCN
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

Publish-DumplingsTaskExport -Key 'HonorSuiteCN' -Value $OldReleases