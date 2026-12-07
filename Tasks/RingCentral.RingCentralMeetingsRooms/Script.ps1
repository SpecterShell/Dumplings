param($Context)

function Read-Installer {
  $Context.InstallerFiles[$InstallerEXE.InstallerUrl] = $InstallerEXEFile = Get-TempFile -Uri $InstallerEXE.InstallerUrl
  # Version
  $Context.CurrentState.Version = ($InstallerEXEFile | Read-ProductVersionRawFromExe).ToString()
  # InstallerSha256
  $InstallerEXE['InstallerSha256'] = (Get-FileHash -Path $InstallerEXEFile -Algorithm SHA256).Hash
  # Preserve the EXE ARP version because its generic installer family cannot be parsed reliably.
  $InstallerEXE['AppsAndFeaturesEntries'] = @(
    [ordered]@{
      DisplayVersion = $Context.CurrentState.Version
    }
  )
  $Context.InstallerFiles[$InstallerMSI.InstallerUrl] = $InstallerMSIFile = Get-TempFile -Uri $InstallerMSI.InstallerUrl
  # InstallerSha256
  $InstallerMSI['InstallerSha256'] = (Get-FileHash -Path $InstallerMSIFile -Algorithm SHA256).Hash
}

function Get-ReleaseNotes {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://support.ringcentral.com/release-notes/ringex/meetings/meetings-rooms.html' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h3[contains(text(), 'Windows')]//following::b[contains(text(), '$($Context.CurrentState.Version.Split('.')[0..1] -join '.')')]//ancestor::div[contains(@class, 'custom-text ')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not $Node.InnerText.Contains('VERSION'); $Node = $Node.NextSibling) {
        if (-not $Node.InnerText.Contains('Release date')) {
          $Node
        }
      }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# EXE
$Context.CurrentState.Installer += $InstallerEXE = [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = 'https://downloads.ringcentral.com/RCM/RC/rooms/win/RingCentralRoomsSetup.exe'
}
$Object1 = Invoke-WebRequest -Uri $InstallerEXE.InstallerUrl -Method Head
$ETag = $Object1.Headers.ETag[0]

# MSI
$Context.CurrentState.Installer += $InstallerMSI = [ordered]@{
  InstallerType = 'msi'
  InstallerUrl  = 'https://downloads.ringcentral.com/RCM/RC/rooms/win/RingCentralRoomsSetup.msi'
}
$Object2 = Invoke-WebRequest -Uri $InstallerMSI.InstallerUrl -Method Head
$ETagMSI = $Object2.Headers.ETag[0]

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  # ETag
  $Context.CurrentState.ETag = @($ETag)
  $Context.CurrentState.ETagMSI = @($ETagMSI)

  Read-Installer
  Get-ReleaseNotes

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
  $Context.CurrentState.ETagMSI = @($ETagMSI)

  Read-Installer
  Get-ReleaseNotes

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

# Case 2: The ETag is unchanged
if ($ETag -in $Context.LastState.ETag) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest (MSI)"
  return
}
if ($ETagMSI -in $Context.LastState.ETagMSI) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest (EXE)"
  return
}

Read-Installer

# Case 3: The current state has an invalid version
if ([string]::IsNullOrWhiteSpace($Context.CurrentState.Version)) {
  throw 'The current state has an invalid version'
}

Get-ReleaseNotes

# Case 4: The ETag has changed, but the SHA256 is not
if ($Context.CurrentState.Installer[0].InstallerSha256 -eq $Context.LastState.Installer[0].InstallerSha256) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The ETag has changed, but the SHA256 is not'

  # ETag
  $Context.CurrentState.ETag = $Context.LastState.ETag + $ETag
  $Context.CurrentState.ETagMSI = $Context.LastState.ETagMSI + $ETagMSI

  Write-DumplingsTaskState -Context $Context
  return
}

# ETag
$Context.CurrentState.ETag = @($ETag)
$Context.CurrentState.ETagMSI = @($ETagMSI)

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
