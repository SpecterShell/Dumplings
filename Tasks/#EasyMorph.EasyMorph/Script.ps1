param($Context)

$OldReleasesPath = Join-Path $PSScriptRoot 'Releases.yaml'
if (Test-Path -Path $OldReleasesPath) {
  $OldReleases = Get-Content -Path $OldReleasesPath -Raw | ConvertFrom-Yaml -Ordered
} else {
  $OldReleases = [ordered]@{}
}
Publish-DumplingsTaskExport -Key 'EasyMorph' -Value $OldReleases

$Object1 = Invoke-WebRequest -Uri 'https://easymorph.com/download/EasyMorph.Version.xml' | Read-ResponseContent | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = "$($Object1.VersionCollection.Version.Major).$($Object1.VersionCollection.Version.Minor).$($Object1.VersionCollection.Version.Build)" -replace '(\.0+)+$'

$HistoryUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
switch -Regex ($HistoryUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.VersionCollection.Version.ReleaseDate | Get-Date -Format 'yyyy-MM-dd'

    $Notes = @($Object1.VersionCollection.Version.ReleaseNotes.ReleaseNote)
    $CurrentHeaderIndex = @(0..($Notes.Count - 1) | Where-Object { $Notes[$_] -match "What's new in v$([regex]::Escape($Context.CurrentState.Version))" })
    if ($CurrentHeaderIndex.Count -gt 0) {
      $StartIndex = $CurrentHeaderIndex[0] + 1
      $NextHeaderIndex = @($StartIndex..($Notes.Count - 1) | Where-Object { $Notes[$_] -match "What's new in v" } | Select-Object -First 1)
      $EndIndex = if ($NextHeaderIndex.Count -gt 0) { $NextHeaderIndex[0] } else { $Notes.Count }
      $ReleaseNotes = $Notes[$StartIndex..($EndIndex - 1)]
    } else {
      $ReleaseNotes = $Notes
    }

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes | Format-Text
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

Publish-DumplingsTaskExport -Key 'EasyMorph' -Value $OldReleases