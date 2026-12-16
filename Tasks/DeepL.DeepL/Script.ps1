param($Context)

function Read-Installer {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # InstallerSha256
  $Context.CurrentState.Installer[0]['InstallerSha256'] = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash
}

function Get-ReleaseTime {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.released | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Object1 = (Invoke-RestMethod -Uri 'https://appdownload.deepl.com/windows/0install/deepl.xml').SelectNodes('//*[name()="implementation" and @stability="stable"]') | Sort-Object -Property { [ChunkVersion]($_.version) } -Bottom 1

# Version
$Context.CurrentState.Version = $Object1.version

# RealVersion
# It seems that while the installer does not write DisplayVersion, the app itself will automatically do that, with the format of x.y.z.
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('.')[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl = 'https://appdownload.deepl.com/windows/0install/DeepLSetup.exe'
}

$Object2 = Invoke-WebRequest -Uri $InstallerUrl -Method Head
$ETag = $Object2.Headers.ETag[0]

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  # ETag
  $Context.CurrentState.ETag = @($ETag)

  Read-Installer
  Get-ReleaseTime

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  Send-DumplingsTaskMessage -Context $Context -FollowLog
  Submit-DumplingsTaskManifest -Context $Context
  return
}

# Case 1: The task is new
if ($Context.Status.Contains('New')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'New task'

  # ETag
  $Context.CurrentState.ETag = @($ETag)

  Read-Installer
  Get-ReleaseTime

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

# Case 2: The version has changed
$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'Updated|Rollbacked' {
    # ETag
    $Context.CurrentState.ETag = @($ETag)

    Read-Installer
    Get-ReleaseTime

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    Submit-DumplingsTaskManifest -Context $Context
    return
  }
}

# Case 3: The version and the ETag have not changed
if ($ETag -in $Context.LastState.ETag) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest"
  return
}

Read-Installer

# Case 4: The current state has an invalid version
if ([string]::IsNullOrWhiteSpace($Context.CurrentState.Version)) {
  throw 'The current state has an invalid version'
}

Get-ReleaseTime

# Case 5: The ETag has changed, but the hash is not
if ($Context.CurrentState.Installer[0].InstallerSha256 -eq $Context.LastState.Installer[0].InstallerSha256) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The ETag has changed, but the SHA256 is not'

  # ETag
  $Context.CurrentState.ETag = $Context.LastState.ETag + $ETag

  Write-DumplingsTaskState -Context $Context
  return
}

# ETag
$Context.CurrentState.ETag = @($ETag)

# Case 6: Both the ETag and the hash have changed
Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The ETag and the hash have changed'
Show-DumplingsTaskState -Context $Context
Write-DumplingsTaskState -Context $Context
Send-DumplingsTaskMessage -Context $Context -FollowLog
Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions @{ IgnorePRCheck = $true }
