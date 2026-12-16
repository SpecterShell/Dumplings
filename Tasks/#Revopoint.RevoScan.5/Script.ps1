param($Context)

$OldReleasesPath = Join-Path $PSScriptRoot 'Releases.yaml'
if (Test-Path -Path $OldReleasesPath) {
  $OldReleases = Get-Content -Path $OldReleasesPath -Raw | ConvertFrom-Yaml -Ordered
} else {
  $OldReleases = [ordered]@{}
}
Publish-DumplingsTaskExport -Key 'RevoScan5' -Value $OldReleases

# en-US
$Object1 = Invoke-RestMethod -Uri 'https://api.infly3d.com/software/version/info' -Method Post -Body (
  @{
    deploy                = 'test'
    sn_code               = 'FFFFFFFFFFFFFF051'
    # The version here should have 4 parts, e.g. v5.4.12.1526, but the version returned by the endpoint only has 3 parts, e.g. v5.4.12
    # Use the 3-parts version anyway
    user_version_string   = $Context.Status.Contains('New') ? 'v5.4.12.1526' : "v$($Context.LastState.Version)"
    version_desc_language = 'en_US'
  } | ConvertTo-Json -Compress
) -ContentType 'application/json'

if ($Object1.code -eq 1000) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}
if ($Object1.code -ne 200) { throw $Object1.msg }

$VersionEN = $Object1.data.target_version -replace '^v'

# zh-CN
$Object2 = Invoke-RestMethod -Uri 'https://api.infly3d.com/software/version/info' -Method Post -Body (
  @{
    deploy                = 'test'
    sn_code               = 'FFFFFFFFFFFFFF051'
    user_version_string   = $Context.Status.Contains('New') ? 'v5.4.12.1526' : "v$($Context.LastState.Version)"
    version_desc_language = 'zh_CN'
  } | ConvertTo-Json -Compress
) -ContentType 'application/json'

if ($Object2.code -eq 1000) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}
if ($Object2.code -ne 200) { throw $Object2.msg }

$VersionCN = $Object2.data.target_version -replace '^v'

if ($VersionEN -ne $VersionCN) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: en-US: ${VersionEN}, zh-CN: ${VersionCN}"
  return
}

# Version
$Context.CurrentState.Version = $VersionEN

$HistoryUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
switch -Regex ($HistoryUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes = $Object1.data.version_desc | Format-Text
    }
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesCN = $Object2.data.version_desc | Format-Text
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

Publish-DumplingsTaskExport -Key 'RevoScan5' -Value $OldReleases