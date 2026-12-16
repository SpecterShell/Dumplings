param($Context)

$OldReleasesPath = Join-Path $PSScriptRoot 'Releases.yaml'
if (Test-Path -Path $OldReleasesPath) {
  $OldReleases = Get-Content -Path $OldReleasesPath -Raw | ConvertFrom-Yaml -Ordered
} else {
  $OldReleases = [ordered]@{}
}
Publish-DumplingsTaskExport -Key 'YealinkUSBConnect' -Value $OldReleases

$Params = @{
  Uri         = 'https://update.yealink.com/yiot-manager/api/v1/external/software/checkVersion'
  Method      = 'Post'
  ContentType = 'application/json;charset=UTF-8'
  Body        = @{
    appId          = '72bbc75337eb4930ad93a5e13e5798d1'
    clientId       = 'H-YUC-00155d31bc02'
    clientType     = 'software'
    clientModel    = 'Yealink-USB-Connect'
    clientPlatform = 'windows'
  } | ConvertTo-Json -Compress
}
# en
$Object1 = Invoke-RestMethod @Params
# zh_CN
$Object2 = Invoke-RestMethod @Params -Headers @{ language = 'zh_CN' }

if ($Object1.data.version -ne $Object2.data.version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: en: $($Object1.data.version), zh_CN: $($Object2.data.version)"
  return
}

# Version
$Context.CurrentState.Version = $Object1.data.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.file.url
}

$HistoryUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
switch -Regex ($HistoryUpdate.StatusFlags -join '|') {
  'New|Changed|Updated|Rollbacked' {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $ReleaseTime = $Object1.data.releaseDate | Get-Date | ConvertTo-UtcDateTime -Id UTC

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes = $Object1.data.releaseNote | Format-Text
    }
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesCN = $Object2.data.releaseNote | Format-Text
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

Publish-DumplingsTaskExport -Key 'YealinkUSBConnect' -Value $OldReleases