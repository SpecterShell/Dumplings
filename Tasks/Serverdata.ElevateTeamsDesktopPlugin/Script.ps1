param($Context)

function Read-Installer {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # Version
  $Context.CurrentState.Version = $InstallerFile | Read-ProductVersionFromExe
  # InstallerSha256
  $Context.CurrentState.Installer[0]['InstallerSha256'] = (Get-FileHash -Path $InstallerFile -Algorithm 'SHA256').Hash
}

# EXE
$Context.CurrentState.Installer += $InstallerEXE = [ordered]@{
  InstallerType = 'nullsoft'
  InstallerUrl  = 'https://cp.serverdata.net/voice/pbx/TeamsWidgetReleases/Default/Latest-Win/elevate-teams-desktop-plugin.exe'
}
$Object1 = Invoke-WebRequest -Uri $InstallerEXE.InstallerUrl -Method Head
$ETag = $Object1.Headers.ETag[0]

# MSI x86
$InstallerMSIx86 = [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  InstallerUrl  = 'https://cp.serverdata.net/voice/pbx/TeamsWidgetReleases/Default/Latest-Win/elevate-teams-desktop-plugin-ia32.msi'
}
$Object2 = Invoke-WebRequest -Uri $InstallerMSIx86.InstallerUrl -Method Head -SkipHttpErrorCheck
if ($Object2.StatusCode -eq 404) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "The x86 MSI is unavailable (404): $($InstallerMSIx86.InstallerUrl)"
  $ETagMSIx86 = $null
} elseif ($Object2.StatusCode -eq 200) {
  $ETagMSIx86 = $Object2.Headers.ETag[0]
  $Context.CurrentState.Installer += $InstallerMSIx86
} else {
  throw "Unexpected HTTP status $($Object2.StatusCode) while querying $($InstallerMSIx86.InstallerUrl)"
}

# MSI x64
$Context.CurrentState.Installer += $InstallerMSIx64 = [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = 'https://cp.serverdata.net/voice/pbx/TeamsWidgetReleases/Default/Latest-Win/elevate-teams-desktop-plugin-x64.msi'
}
$Object3 = Invoke-WebRequest -Uri $InstallerMSIx64.InstallerUrl -Method Head
$ETagMSIx64 = $Object3.Headers.ETag[0]

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  # ETag
  $Context.CurrentState.ETag = @($ETag)
  if ($ETagMSIx86) { $Context.CurrentState.ETagMSIx86 = @($ETagMSIx86) }
  $Context.CurrentState.ETagMSIx64 = @($ETagMSIx64)

  Read-Installer

  $SubmissionOptions = [ordered]@{}
  if (-not $ETagMSIx86 -and $Context.CurrentState.Version -eq '1.1.8') {
    $SubmissionOptions['WinGetPruneUnmatchedInstallers'] = $true
  }
  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  Send-DumplingsTaskMessage -Context $Context -FollowLog
  Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions
  return
}

# Case 1: The task is new
if ($Context.Status.Contains('New')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'New task'

  # ETag
  $Context.CurrentState.ETag = @($ETag)
  if ($ETagMSIx86) { $Context.CurrentState.ETagMSIx86 = @($ETagMSIx86) }
  $Context.CurrentState.ETagMSIx64 = @($ETagMSIx64)

  Read-Installer

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

# Case 2: The ETag is unchanged
if ($ETag -in $Context.LastState.ETag) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest (EXE)"
  return
}
if ($ETagMSIx86 -and $ETagMSIx86 -in $Context.LastState.ETagMSIx86) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest (WiX x86)"
  return
}
if ($ETagMSIx64 -in $Context.LastState.ETagMSIx64) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest (WiX x64)"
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
  if ($ETagMSIx86) { $Context.CurrentState.ETagMSIx86 = $Context.LastState.ETagMSIx86 + $ETagMSIx86 }
  $Context.CurrentState.ETagMSIx64 = $Context.LastState.ETagMSIx64 + $ETagMSIx64

  Write-DumplingsTaskState -Context $Context
  return
}

# ETag
$Context.CurrentState.ETag = @($ETag)
if ($ETagMSIx86) { $Context.CurrentState.ETagMSIx86 = @($ETagMSIx86) }
$Context.CurrentState.ETagMSIx64 = @($ETagMSIx64)

# Case 6: The ETag, the SHA256 and the version have changed
$CustomSingleUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
$SubmissionOptions = [ordered]@{}
if (($CustomSingleUpdate.StatusFlags -join '|') -notmatch 'Updated|Rollbacked') {
  # Case 5: The ETag and the SHA256 have changed, but the version is not
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The ETag and the SHA256 have changed, but the version is not'
  $SubmissionOptions['IgnorePRCheck'] = $true
}
if (-not $ETagMSIx86 -and $Context.CurrentState.Version -eq '1.1.8') {
  $SubmissionOptions['WinGetPruneUnmatchedInstallers'] = $true
}
Show-DumplingsTaskState -Context $Context
Write-DumplingsTaskState -Context $Context
Send-DumplingsTaskMessage -Context $Context -FollowLog
Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions
