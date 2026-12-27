param($Context)

function Read-Installer {
  $Context.InstallerFiles[$InstallerMSI.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerMSI.InstallerUrl
  # Version
  Import-DumplingsPlugin 'Installer.MSI'
  $Context.CurrentState.Version = $InstallerFile | Read-ProductVersionFromMsi
  # InstallerSha256
  $InstallerMSI['InstallerSha256'] = (Get-FileHash -Path $InstallerFile -Algorithm 'SHA256').Hash
  $InstallerEXE['ProductCode'] = "Box for Office $($Context.CurrentState.Version)"
}

# MSI
$Context.CurrentState.Installer += $InstallerMSI = [ordered]@{
  InstallerType = 'msi'
  InstallerUrl  = 'https://e3.boxcdn.net/box-installers/boxforoffice/currentrelease/BoxForOffice.msi'
}
$Object1 = Invoke-WebRequest -Uri $InstallerMSI.InstallerUrl -Method Head
$ETag = $Object1.Headers.ETag[0]

# EXE
$Context.CurrentState.Installer += $InstallerEXE = [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = 'https://e3.boxcdn.net/box-installers/boxforoffice/currentrelease/BoxForOffice.exe'
}
$Object2 = Invoke-WebRequest -Uri $InstallerEXE.InstallerUrl -Method Head
$ETagEXE = $Object2.Headers.ETag[0]

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  # ETag
  $Context.CurrentState.ETag = @($ETag)
  $Context.CurrentState.ETagEXE = @($ETagEXE)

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

  # ETag
  $Context.CurrentState.ETag = @($ETag)
  $Context.CurrentState.ETagEXE = @($ETagEXE)

  Read-Installer

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

# Case 2: The ETag is unchanged
if ($ETag -in $Context.LastState.ETag) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest (MSI)"
  return
}
if ($ETagEXE -in $Context.LastState.ETagEXE) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest (EXE)"
  return
}

Read-Installer

# Case 3: The current state has an invalid version
if ([string]::IsNullOrWhiteSpace($Context.CurrentState.Version)) {
  throw 'The current state has an invalid version'
}

# Case 4: The ETag has changed, but the SHA256 is not
if ($Context.CurrentState.Installer[0].InstallerSha256 -eq $Context.LastState.Installer[0].InstallerSha256) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The ETag has changed, but the SHA256 is not'

  # ETag
  $Context.CurrentState.ETag = $Context.LastState.ETag + $ETag
  $Context.CurrentState.ETagEXE = $Context.LastState.ETagEXE + $ETagEXE

  Write-DumplingsTaskState -Context $Context
  return
}

# ETag
$Context.CurrentState.ETag = @($ETag)
$Context.CurrentState.ETagEXE = @($ETagEXE)

# Case 6: The ETag, the SHA256 and the version have changed
$CustomSingleUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
$SubmissionOptions = [ordered]@{}
if (($CustomSingleUpdate.StatusFlags -join '|') -notmatch 'Updated|Rollbacked') {
  # Case 5: The ETag and the SHA256 have changed, but the version is not
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The ETag and the SHA256 have changed, but the version is not'
  $SubmissionOptions['IgnorePRCheck'] = $true
}
Show-DumplingsTaskState -Context $Context
Write-DumplingsTaskState -Context $Context
Send-DumplingsTaskMessage -Context $Context -FollowLog
Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions
