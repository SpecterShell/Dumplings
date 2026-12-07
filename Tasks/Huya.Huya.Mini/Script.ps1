param($Context)

function Read-Installer {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # Version
  $Context.CurrentState.Version = ($InstallerFile | Read-FileVersionRawFromExe).ToString()
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.huya.com/huyapc/install/HuyaMiniClient.exe'
}

$Object1 = Invoke-WebRequest -Uri $Context.CurrentState.Installer[0].InstallerUrl -Method Head
# Hash
$Context.CurrentState.Hash = $Object1.Headers.'x-oss-hash-crc64ecma'[0]

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  Read-Installer

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  Send-DumplingsTaskMessage -Context $Context -FollowLog
  Submit-DumplingsTaskManifest -Context $Context
  return
}

# Case 1: The task is new
if ($Context.Status.Contains('New')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'New task'

  Read-Installer

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

# Case 2: The hash is changed
if ($Context.CurrentState.Hash -eq $Context.LastState.Hash) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest"
  return
}

Read-Installer

# Case 3: The current state has an invalid version
if ([string]::IsNullOrWhiteSpace($Context.CurrentState.Version)) {
  throw 'The current state has an invalid version'
}

$CustomSingleUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($CustomSingleUpdate.StatusFlags -join '|') {
  # Case 5: The hash and the version have changed
  'Updated|Rollbacked' {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    Submit-DumplingsTaskManifest -Context $Context
  }
  # Case 4: The hash has changed, but the version is not
  # The installer might be updated without changing the version (e.g., virus database update)
  # Force submit the manifest even if neither the version nor the installer has changed
  Default {
    Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The hash has changed, but the version is not'
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions @{ IgnorePRCheck = $true }
  }
}
