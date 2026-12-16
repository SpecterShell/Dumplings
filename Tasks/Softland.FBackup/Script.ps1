param($Context)

$ExportFBackup = Get-DumplingsTaskExport -From '#Softland.FBackup' -Key 'FBackup'

function Read-Installer {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # Version
  $Context.CurrentState.Version = $InstallerFile | Read-ProductVersionFromExe
  # InstallerSha256
  $Context.CurrentState.Installer[0]['InstallerSha256'] = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash
}

function Get-ReleaseNotes {
  try {
    if (($null -ne $ExportFBackup) -and $ExportFBackup.Contains($Context.CurrentState.Version)) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $ExportFBackup[$Context.CurrentState.Version].ReleaseTime | Get-Date -AsUTC

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportFBackup[$Context.CurrentState.Version].ReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.fbackup.com/download/setup/fbsetup-full.exe'
}

$Object1 = Invoke-WebRequest -Uri $Context.CurrentState.Installer[0].InstallerUrl -Method Head
# Last Modified
$Context.CurrentState.LastModified = $Object1.Headers.'Last-Modified'[0]

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  Read-Installer
  Get-ReleaseNotes

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  Send-DumplingsTaskMessage -Context $Context -FollowLog
  if ($Context.CurrentState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[-1]) {
    Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Major version update. The WinGet package needs to be updated'
  } else {
    Submit-DumplingsTaskManifest -Context $Context
  }
  return
}

# Case 1: The task is new
if ($Context.Status.Contains('New')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'New task'

  Read-Installer
  Get-ReleaseNotes

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

# Case 2: The Last Modified is unchanged
if ([datetime]$Context.CurrentState.LastModified -eq [datetime]$Context.LastState.LastModified) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest"
  return
} elseif ([datetime]$Context.CurrentState.LastModified -lt [datetime]$Context.LastState.LastModified) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "The last modified datetime from the current state `"$($Context.CurrentState.LastModified)`" is older than the one from the last state `"$($Context.LastState.LastModified)`""
  return
}

Read-Installer

# Case 3: The current state has an invalid version
if ([string]::IsNullOrWhiteSpace($Context.CurrentState.Version)) {
  throw 'The current state has an invalid version'
}

Get-ReleaseNotes

# Case 4: The Last Modified has changed, but the SHA256 is not
if ($Context.CurrentState.Installer[0].InstallerSha256 -eq $Context.LastState.Installer[0].InstallerSha256) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The Last Modified has changed, but the SHA256 is not'

  Write-DumplingsTaskState -Context $Context
  return
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  # Case 6: The Last Modified, the SHA256 and the version have changed
  'Updated|Rollbacked' {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    if ($Context.CurrentState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[-1]) {
      Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Major version update. The WinGet package needs to be updated'
    } else {
      Submit-DumplingsTaskManifest -Context $Context
    }
  }
  # Case 5: The Last Modified and the SHA256 have changed, but the version is not
  Default {
    Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The Last Modified and the SHA256 have changed, but the version is not'
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    if ($Context.CurrentState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[-1]) {
      Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Major version update. The WinGet package needs to be updated'
    } else {
      Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions @{ IgnorePRCheck = $true }
    }
  }
}
