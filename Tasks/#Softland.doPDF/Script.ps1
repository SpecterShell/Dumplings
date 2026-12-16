param($Context)

$OldReleasesPath = Join-Path $PSScriptRoot 'Releases.yaml'
if (Test-Path -Path $OldReleasesPath) {
  $OldReleases = Get-Content -Path $OldReleasesPath -Raw | ConvertFrom-Yaml -Ordered
} else {
  $OldReleases = [ordered]@{}
}
Publish-DumplingsTaskExport -Key 'doPDF' -Value $OldReleases

$Object1 = Invoke-RestMethod -Uri 'https://www.dopdf.com/update-check.html?key=141B-80AD-17E2-11E9-97B7-0CC4-7AC3-5A11'

# Version
$Context.CurrentState.Version = "$($Object1.DOPDF.BUILDS.BUILD[0].MAJORVER).$($Object1.DOPDF.BUILDS.BUILD[0].MINORVER).$($Object1.DOPDF.BUILDS.BUILD[0].BUILD)"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.DOPDF.DOWNLOAD.LINK
}

$HistoryUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
switch -Regex ($HistoryUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Object1.DOPDF.BUILDS.BUILD[0].DATE, 'dd-MM-yyyy', $null) | Get-Date -Format 'yyyy-MM-dd'

    $ReleaseNotes = @()
    if ($Object1.DOPDF.BUILDS.BUILD[0].SelectSingleNode('UPDATES')) {
      $ReleaseNotes += $Object1.DOPDF.BUILDS.BUILD[0].UPDATES.UPDATE
    }
    if ($Object1.DOPDF.BUILDS.BUILD[0].SelectSingleNode('FIXES')) {
      $ReleaseNotes += $Object1.DOPDF.BUILDS.BUILD[0].FIXES.FIX
    }
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes = $ReleaseNotes | Format-Text
    }

    $OldReleases[$Context.CurrentState.Version] = [ordered]@{
      ReleaseTime  = $Context.CurrentState.ReleaseTime
      ReleaseNotes = $ReleaseNotes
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

Publish-DumplingsTaskExport -Key 'doPDF' -Value $OldReleases