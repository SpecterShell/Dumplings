param($Context)

$ExportPartitionMaster = Get-DumplingsTaskExport -From '#EaseUS.PartitionMaster' -Key 'PartitionMaster'

$Object1 = Invoke-RestMethod -Uri 'https://download.easeus.com/api2/index.php/Apicp/Drwdl202004/index/' -Method Post -Body @{
  exeNumber = 100000
  pid       = 5
  version   = 'free'
}

# Version
$Context.CurrentState.Version = $Object1.data.curNum

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.download
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Updated' {
    try {
      if (($null -ne $ExportPartitionMaster) -and $ExportPartitionMaster.Contains($Context.CurrentState.Version)) {
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ExportPartitionMaster[$Context.CurrentState.Version].ReleaseNotes
        }

        # ReleaseNotes (zh-CN)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ExportPartitionMaster[$Context.CurrentState.Version].ReleaseNotesCN
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes for version $($Context.CurrentState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
    # RealVersion
    Import-DumplingsPlugin 'Installer.Inno'
    $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromInno

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    Submit-DumplingsTaskManifest -Context $Context
  }
}
