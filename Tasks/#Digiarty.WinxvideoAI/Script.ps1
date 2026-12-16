param($Context)

$OldReleasesPath = Join-Path $PSScriptRoot 'Releases.yaml'
if (Test-Path -Path $OldReleasesPath) {
  $OldReleases = Get-Content -Path $OldReleasesPath -Raw | ConvertFrom-Yaml -Ordered
} else {
  $OldReleases = [ordered]@{}
}
Publish-DumplingsTaskExport -Key 'DigiartyWinxvideoAI' -Value $OldReleases

# Version and release date
$Object1 = Invoke-RestMethod -Uri 'https://www.winxdvd.com/winxvideo-ai/upgrade/version-update.json'

# Localized upgrade logs (the Simplified Chinese feed carries a UTF-8 BOM)
$Object2 = (Invoke-WebRequest -Uri $Object1.en).Content.TrimStart([char]0xFEFF) | ConvertFrom-Json
$Object3 = (Invoke-WebRequest -Uri $Object1.'zh-hans').Content.TrimStart([char]0xFEFF) | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Object1.version

$HistoryUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
switch -Regex ($HistoryUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.date

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes = ($Object2.upgrade.upgradelog -join "`n") -replace '#new#', $Context.CurrentState.Version | ConvertFrom-Html | Get-TextContent | Format-Text
    }

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesCN = ($Object3.upgrade.upgradelog -join "`n") -replace '#new#', $Context.CurrentState.Version | ConvertFrom-Html | Get-TextContent | Format-Text
    }

    $OldReleases[$Context.CurrentState.Version] = [ordered]@{
      ReleaseTime    = $Context.CurrentState.ReleaseTime
      ReleaseNotesEn = $ReleaseNotes
      ReleaseNotesZh = $ReleaseNotesCN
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

Publish-DumplingsTaskExport -Key 'DigiartyWinxvideoAI' -Value $OldReleases