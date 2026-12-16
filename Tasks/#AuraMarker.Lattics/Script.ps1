param($Context)

$OldReleasesPath = Join-Path $PSScriptRoot 'Releases.yaml'
if (Test-Path -Path $OldReleasesPath) {
  $OldReleases = Get-Content -Path $OldReleasesPath -Raw | ConvertFrom-Yaml -Ordered
} else {
  $OldReleases = [ordered]@{}
}
Publish-DumplingsTaskExport -Key 'Lattics' -Value $OldReleases

# Global
$Object1 = Invoke-RestMethod -Uri 'https://itunes.apple.com/lookup?id=1575605022&country=US&lang=en_us'
# China
$Object2 = Invoke-RestMethod -Uri 'https://itunes.apple.com/lookup?id=1575605022&country=CN&lang=zh_cn'

$ResultGlobal = @($Object1.results)
$ResultChina = @($Object2.results)
if ($ResultGlobal.Count -eq 0) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message 'The Global iTunes lookup returned no result'
  return
}
if ($ResultChina.Count -eq 0) {
  # The app is no longer listed on the China storefront, so only Global is comparable
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'The China iTunes lookup returned no result; using the Global version only'
} elseif ($ResultGlobal[0].version -ne $ResultChina[0].version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: Global: $($ResultGlobal[0].version), China: $($ResultChina[0].version)"
  return
}

# Version
$Context.CurrentState.Version = $ResultGlobal[0].version

$HistoryUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
switch -Regex ($HistoryUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $ReleaseTime = $ResultGlobal[0].currentVersionReleaseDate.ToUniversalTime()

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes = $ResultGlobal[0].releaseNotes | Format-Text
    }
    # ReleaseNotes (zh-CN)
    $ReleaseNotesCN = $ResultChina.Count -gt 0 ? ($ResultChina[0].releaseNotes | Format-Text) : ''
    if ($ReleaseNotesCN) {
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }

    $OldReleases[$Context.CurrentState.Version] = [ordered]@{
      ReleaseTime    = $ReleaseTime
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

Publish-DumplingsTaskExport -Key 'Lattics' -Value $OldReleases