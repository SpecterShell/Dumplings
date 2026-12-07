param($Context)

function Read-Installer {
  $InstallerFile = Get-TempFile -Uri $Uri
  # Version
  $Context.CurrentState.Version = $InstallerFile | Read-ProductVersionFromMsi
  $ShortVersion = $Context.CurrentState.Version -replace '(\.0)+$'
  # Installer
  $Context.CurrentState.Installer += [ordered]@{
    InstallerUrl    = "https://download.oracle.com/java/25/archive/jdk-${ShortVersion}_windows-x64_bin.msi"
    InstallerSha256 = $InstallerSha256
  }
  $Context.InstallerFiles[$Context.CurrentState.Installer[-1].InstallerUrl] = $InstallerFile
}

$Uri = 'https://download.oracle.com/java/25/latest/jdk-25_windows-x64_bin.msi'
$InstallerSha256 = (Invoke-RestMethod -Uri "${Uri}.sha256").Trim().ToUpper()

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

# Case 2: The SHA256 is unchanged
if ($InstallerSha256 -eq $Context.LastState.Installer[0].InstallerSha256) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest"
  return
}

Read-Installer

# Case 3: The current state has an invalid version
if ([string]::IsNullOrWhiteSpace($Context.CurrentState.Version)) {
  throw 'The current state has an invalid version'
}

# Case 5: The SHA256 and the version have changed
$CustomSingleUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
$SubmissionOptions = [ordered]@{}
if (($CustomSingleUpdate.StatusFlags -join '|') -notmatch 'Updated|Rollbacked') {
  # Case 4: The SHA256 has changed, but the version is not
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The SHA256 has changed, but the version is not'
  $SubmissionOptions['IgnorePRCheck'] = $true
}
Show-DumplingsTaskState -Context $Context
Write-DumplingsTaskState -Context $Context
Send-DumplingsTaskMessage -Context $Context -FollowLog
Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions
