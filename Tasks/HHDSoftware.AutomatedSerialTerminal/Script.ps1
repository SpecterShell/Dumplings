param($Context)

function Read-Installer {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'config.ini' | Out-Host
  $Object2 = Join-Path $InstallerFileExtracted 'config.ini' | Get-Item | Get-Content -Raw | ConvertFrom-Ini
  # Version
  $Context.CurrentState.Version = "$($Object2.Configuration.MAJOR).$($Object2.Configuration.MINOR).$($Object2.Configuration.REVISION).$($Object2.Configuration.BUILD)"
  # InstallerSha256
  $Context.CurrentState.Installer[0]['InstallerSha256'] = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash
  Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}

function Get-ReleaseNotes {
  try {
    $Object3 = Invoke-WebRequest -Uri 'https://hhdsoftware.com/serial-port-terminal/history' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//div[@class='p-vh-item' and contains(.//div[@class='p-vh-item-header-title'], '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match($ReleaseNotesTitleNode.SelectSingleNode('.//div[@class="p-vh-item-header-title"]').InnerText, '(\d{1,2}/\d{1,2}/20\d{2})').Groups[1].Value,
        'M/dd/yyyy',
        $null
      ).ToString('yyyy-MM-dd')

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('.//div[@class="p-vh-item-main-title"]/following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# Installer
$Context.CurrentState.Installer += $Installer = [ordered]@{
  InstallerUrl = 'https://hhdsoftware.com/download/automated-serial-terminal.exe'
}
$Object1 = Invoke-WebRequest -Uri $Installer.InstallerUrl -Method Head -UserAgent $WinGetUserAgent
# Last Modified
$Context.CurrentState.LastModified = $Object1.Headers.'Last-Modified'[0]

$Context.CurrentState.Installer += $InstallerArm64 = [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = 'https://hhdsoftware.com/download/automated-serial-terminal-arm64.exe'
}
$Object2 = Invoke-WebRequest -Uri $InstallerArm64.InstallerUrl -Method Head
# Last Modified
$Context.CurrentState.LastModifiedArm64 = $Object2.Headers.'Last-Modified'[0]

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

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

  Read-Installer
  Get-ReleaseNotes

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

# Case 2: The Last Modified is unchanged
if ([datetime]$Context.CurrentState.LastModified -eq [datetime]$Context.LastState.LastModified) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest (x64)"
  return
} elseif ([datetime]$Context.CurrentState.LastModified -le [datetime]$Context.LastState.LastModified) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "The last modified datetime from the current state `"$($Context.CurrentState.LastModified)`" is older than the one from the last state `"$($Context.LastState.LastModified)`" (x64)"
  return
}
if ([datetime]$Context.CurrentState.LastModifiedArm64 -le [datetime]$Context.LastState.LastModifiedArm64) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest (arm64)"
  return
} elseif ([datetime]$Context.CurrentState.LastModifiedArm64 -lt [datetime]$Context.LastState.LastModifiedArm64) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "The last modified datetime from the current state `"$($Context.CurrentState.LastModifiedArm64)`" is older than the one from the last state `"$($Context.LastState.LastModifiedArm64)`" (arm64)"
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

# Case 6: The Last Modified, the SHA256 and the version have changed
$CustomSingleUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
$SubmissionOptions = [ordered]@{}
if (($CustomSingleUpdate.StatusFlags -join '|') -notmatch 'Updated|Rollbacked') {
  # Case 5: The Last Modified and the SHA256 have changed, but the version is not
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The Last Modified and the SHA256 have changed, but the version is not'
  $SubmissionOptions['IgnorePRCheck'] = $true
}
Show-DumplingsTaskState -Context $Context
Write-DumplingsTaskState -Context $Context
Send-DumplingsTaskMessage -Context $Context -FollowLog
Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions
