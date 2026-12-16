param($Context)

$OldReleasesPath = Join-Path $PSScriptRoot 'Releases.yaml'
if (Test-Path -Path $OldReleasesPath) {
  $OldReleases = Get-Content -Path $OldReleasesPath -Raw | ConvertFrom-Yaml -Ordered
} else {
  $OldReleases = [ordered]@{}
}
Publish-DumplingsTaskExport -Key 'ZWCAD2025' -Value $OldReleases

$Object1 = Invoke-WebRequest -Uri 'https://upgrade-online.zwsoft.cn/zwcad/cad/2025/ZwServerUpdateConfig.xml' | Read-ResponseContent | ConvertFrom-Xml

if ($Object1.ServerConfigs.ZWCAD_X64.'en-US'.version -ne $Object1.ServerConfigs.ZWCAD_X64.'zh-CN'.version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: en-US: $($Object1.ServerConfigs.ZWCAD_X64.'en-US'.version), zh-CN: $($Object1.ServerConfigs.ZWCAD_X64.'zh-CN'.version)"
  return
}

# Version
$Context.CurrentState.Version = $Object1.ServerConfigs.ZWCAD_X64.'zh-CN'.version

$HistoryUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
switch -Regex ($HistoryUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesEN = $Object1.ServerConfigs.ZWCAD_X64.'en-US'.content.Replace('^', "`n") | Format-Text
    }
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesCN = $Object1.ServerConfigs.ZWCAD_X64.'zh-CN'.content.Replace('^', "`n") | Format-Text
    }

    $OldReleases[$Context.CurrentState.Version] = [ordered]@{
      ReleaseNotesEN = $ReleaseNotesEN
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

Publish-DumplingsTaskExport -Key 'ZWCAD2025' -Value $OldReleases