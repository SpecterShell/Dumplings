param($Context)

$ExportWondershareUpgradeInfo = Get-DumplingsTaskExport -From '#Wondershare' -Key 'WondershareUpgradeInfo'

$Context.CurrentState = $ExportWondershareUpgradeInfo['14204']


$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      # PackageName
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'PackageName'
        Value = "Wondershare UniConverter $($Context.CurrentState.Version.Split('.')[0])"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
    # RealVersion
    $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    if ($Context.CurrentState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[-1]) {
      Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Major version update. The WinGet package needs to be updated'
    } else {
      Submit-DumplingsTaskManifest -Context $Context
    }
  }
}
