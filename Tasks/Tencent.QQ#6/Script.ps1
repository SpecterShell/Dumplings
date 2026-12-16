param($Context)

$ExportQQApps = Get-DumplingsTaskExport -From '#Tencent.QQ' -Key 'QQApps'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $ExportQQApps.downloadUrl.Replace('dldir1.qq.com', 'dldir1v6.qq.com')
}

if ($Context.CurrentState.Installer[0].InstallerUrl -notmatch '\d+\.\d+\.\d+.\d{6}') {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The version does not contain 6-digits build number'
  return
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+\.\d+\.\d+.\d+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $ExportQQApps.updateDate | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-FileVersionFromExe

  try {
    $Object3 = Invoke-WebRequest -Uri 'https://im.qq.com/pcqq/support.html'
    $Object4 = Invoke-RestMethod -Uri ('https:' + [regex]::Match($Object3.Content, 'rainbowConfigUrl\s*=\s*"(.+?)"').Groups[1].Value) | Get-EmbeddedJson -StartsFrom 'var params= ' | ConvertFrom-Json

    $ReleaseNotesObject = $Object4.log.Where({ $_.version.EndsWith($ExportQQApps.version) }, 'First')
    if ($ReleaseNotesObject) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject[0].feature | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
