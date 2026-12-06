param($Context)

$Context.CurrentState = $Global:DumplingsStorage.WondershareUpgradeInfo['5374']

if ($Context.CurrentState.Installer[0].InstallerUrl.Contains('_gray')) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "The version $($Context.CurrentState.Version) is an A/B test version"
  return
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    $Object2 = Invoke-RestMethod -Uri 'https://pixsoapi.edrawsoft.cn/api/helpcenter/draw/tutorial/list?class_id=6&product=2&platform=51'

    if ($Object2.data[0].content.Contains($Context.CurrentState.Version)) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($Object2.data[0].content, '(20\d{2}年\d{1,2}月\d{1,2}日)').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
