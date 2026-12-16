param($Context)

$Uri1 = 'https://storage.googleapis.com/pulsehd/PulseHD Setup.exe'
$Uri2 = 'https://storage.googleapis.com/pulsehd/PulseHD.msi'
$Object1 = Invoke-WebRequest -Uri $Uri1 -Method Head
# Hash
$Context.CurrentState.Hash = $Object1.Headers.'x-goog-hash'.Where({ $_.StartsWith('md5=') }, 'First')[0] -replace '^md5='

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  $InstallerFile = Get-TempFile -Uri $Uri1
  # Version
  $Context.CurrentState.Version = $InstallerFile | Read-ProductVersionFromExe

  try {
    $UriA = "https://storage.googleapis.com/pulsehd/PulseHD Setup $($Context.CurrentState.Version).exe"
    $null = Invoke-WebRequest -Uri $UriA -Method Head
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      InstallerType = 'nullsoft'
      InstallerUrl  = $UriA
    }
    $Context.CurrentState.Installer += [ordered]@{
      InstallerType = 'wix'
      InstallerUrl  = "https://storage.googleapis.com/pulsehd/PulseHD $($Context.CurrentState.Version).msi"
    }
    # Mode
    $Context.CurrentState.Mode = $true
  } catch {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "${UriA} doesn't exist, fallback to ${Uri1}"
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      InstallerType   = 'nullsoft'
      InstallerUrl    = $Uri1
      InstallerSha256 = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash
    }
    $Context.CurrentState.Installer += [ordered]@{
      InstallerType = 'wix'
      InstallerUrl  = $Uri2
    }
    # Mode
    $Context.CurrentState.Mode = $false
  }

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  Send-DumplingsTaskMessage -Context $Context -FollowLog
  Submit-DumplingsTaskManifest -Context $Context
  return
}

# Case 1: The task is new
if ($Context.Status.Contains('New')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'New task'

  $InstallerFile = Get-TempFile -Uri $Uri1
  # Version
  $Context.CurrentState.Version = $InstallerFile | Read-ProductVersionFromExe

  try {
    $UriA = "https://storage.googleapis.com/pulsehd/PulseHD Setup $($Context.CurrentState.Version).exe"
    $null = Invoke-WebRequest -Uri $UriA -Method Head
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      InstallerType = 'nullsoft'
      InstallerUrl  = $UriA
    }
    $Context.CurrentState.Installer += [ordered]@{
      InstallerType = 'wix'
      InstallerUrl  = "https://storage.googleapis.com/pulsehd/PulseHD $($Context.CurrentState.Version).msi"
    }
    # Mode
    $Context.CurrentState.Mode = $true
  } catch {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "${UriA} doesn't exist, fallback to ${Uri1}"
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      InstallerType   = 'nullsoft'
      InstallerUrl    = $Uri1
      InstallerSha256 = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash
    }
    $Context.CurrentState.Installer += [ordered]@{
      InstallerType = 'wix'
      InstallerUrl  = $Uri2
    }
    # Mode
    $Context.CurrentState.Mode = $false
  }

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

if ($Context.CurrentState.Hash -eq $Context.LastState.Hash) {
  # The hash is unchanged, so let's check if the alternative installer URL exists
  if ($Context.LastState.Mode -eq $true) {
    # If the alternative installer URL exists, don't fallback to the main one
    Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest"
    return
  } else {
    # Version
    $Context.CurrentState.Version = $Context.LastState.Version

    try {
      $UriA = "https://storage.googleapis.com/pulsehd/PulseHD Setup $($Context.CurrentState.Version).exe"
      $null = Invoke-WebRequest -Uri $UriA -Method Head
      # Installer
      $Context.CurrentState.Installer += [ordered]@{
        InstallerType = 'nullsoft'
        InstallerUrl  = $UriA
      }
      $Context.CurrentState.Installer += [ordered]@{
        InstallerType = 'wix'
        InstallerUrl  = "https://storage.googleapis.com/pulsehd/PulseHD $($Context.CurrentState.Version).msi"
      }
      # Mode
      $Context.CurrentState.Mode = $true

      # Case 2: The hash is unchanged, but an alternative installer URL is detected
      Write-DumplingsTaskLog -Context $Context -Level Info -Message 'An alternative installer URL is detected'
      Show-DumplingsTaskState -Context $Context
      Write-DumplingsTaskState -Context $Context
      return
    } catch {
      # Case 3: The hash is unchanged, and the alternative installer URL doesn't exist
      return
    }
  }
} else {
  # The hash has changed
  $InstallerFile = Get-TempFile -Uri $Uri1
  # Version
  $Context.CurrentState.Version = $InstallerFile | Read-ProductVersionFromExe

  try {
    # The hash has changed, while an alternative installer URL is detected
    $UriA = "https://storage.googleapis.com/pulsehd/PulseHD Setup $($Context.CurrentState.Version).exe"
    $null = Invoke-WebRequest -Uri $UriA -Method Head
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      InstallerType = 'nullsoft'
      InstallerUrl  = $UriA
    }
    $Context.CurrentState.Installer += [ordered]@{
      InstallerType = 'wix'
      InstallerUrl  = "https://storage.googleapis.com/pulsehd/PulseHD $($Context.CurrentState.Version).msi"
    }
    # Mode
    $Context.CurrentState.Mode = $true
  } catch {
    # The hash has changed, but the alternative installer URL doesn't exist
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "${UriA} doesn't exist, fallback to ${Uri1}"
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      InstallerType   = 'nullsoft'
      InstallerUrl    = $Uri1
      InstallerSha256 = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash
    }
    $Context.CurrentState.Installer += [ordered]@{
      InstallerType = 'wix'
      InstallerUrl  = $Uri2
    }
    # Mode
    $Context.CurrentState.Mode = $false
  }

  $TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
  switch -Regex ($TaskUpdate.StatusFlags -join '|') {
    # Case 5: The installer URL has changed
    'Changed|Updated|Rollbacked' {
      Show-DumplingsTaskState -Context $Context
      Write-DumplingsTaskState -Context $Context
      Send-DumplingsTaskMessage -Context $Context -FollowLog
    }
    # Case 6: The hash and the version have changed
    'Updated|Rollbacked' {
      Submit-DumplingsTaskManifest -Context $Context
    }
    # Case 4: The hash has changed, but the version is not
    Default {
      Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The hash has changed, but the version is not'
      Show-DumplingsTaskState -Context $Context
      Write-DumplingsTaskState -Context $Context
      Send-DumplingsTaskMessage -Context $Context -FollowLog
      Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions @{ IgnorePRCheck = $true }
    }
  }
}
