param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://xiaoyi.huawei.com/work/' | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//script[@id="common"]').InnerHtml | ConvertFrom-Json
$Object3 = Invoke-RestMethod -Uri "$($Object2.config.xyWork.xyWorkClientDownloadJsonUrl)?t=$([DateTime]::UtcNow.Ticks)"

# Version
$Context.CurrentState.Version = $Object3.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object3.win.url | Split-Uri -LeftPart Path
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ReleaseNotesObject = $Object3.updateLog.Where({ $_.version -eq $Context.CurrentState.Version }, 'First')
    if ($ReleaseNotesObject) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $ReleaseNotesObject[0].publishedAt.ToUniversalTime()

      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject[0].notesList | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
