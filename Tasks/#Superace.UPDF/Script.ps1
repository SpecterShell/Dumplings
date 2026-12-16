param($Context)

$OldReleasesPath = Join-Path $PSScriptRoot 'Releases.yaml'
if (Test-Path -Path $OldReleasesPath) {
  $OldReleases = Get-Content -Path $OldReleasesPath -Raw | ConvertFrom-Yaml -Ordered
} else {
  $OldReleases = [ordered]@{}
}
Publish-DumplingsTaskExport -Key 'UPDF' -Value $OldReleases

# en-US
$Object1 = Invoke-RestMethod -Uri 'https://api.updf.com/v1/common/checkUpdate' -Headers @{
  'Accept-Language' = 'en-US'
  'Authorization'   = 'Basic dXBkZl93aW5fdjE6aTQwRGNsZiRzMF9kbWxYOXo0RiZkYzk4eEdtNWc0eHE='
  'Device-Type'     = 'WIN'
}
# zh-CN
$Object2 = Invoke-RestMethod -Uri 'https://api.updf.com/v1/common/checkUpdate' -Headers @{
  'Accept-Language' = 'zh-CN'
  'Authorization'   = 'Basic dXBkZl93aW5fdjE6aTQwRGNsZiRzMF9kbWxYOXo0RiZkYzk4eEdtNWc0eHE='
  'Device-Type'     = 'WIN'
}

if ($Object1.data.version -ne $Object2.data.version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: Global: $($Object1.data.version), China: $($Object2.data.version)"
  return
}

# Version
$Context.CurrentState.Version = $Object1.data.version

$HistoryUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
switch -Regex ($HistoryUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes = $Object1.data.content | Format-Text
    }
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesCN = $Object2.data.content | Format-Text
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

Publish-DumplingsTaskExport -Key 'UPDF' -Value $OldReleases