param($Context)

$Uri1 = 'https://cdn.freedom.to/installers/FreedomSetup.exe'
$Object1 = Invoke-WebRequest -Uri $Uri1 -Method Head
# Hash
$Context.CurrentState.LastModified = $Object1.Headers.'Last-Modified'[0]

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  $InstallerFile = Get-TempFile -Uri $Uri1
  # Version
  $Context.CurrentState.Version = $InstallerFile | Read-ProductVersionFromExe
  # InstallerSha256
  $Context.CurrentState.InstallerSha256 = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash

  try {
    $Uri2 = "https://cdn.freedom.to/installers/win/FreedomSetup-$($Context.CurrentState.Version).exe"
    $null = Invoke-WebRequest -Uri $Uri2 -Method Head
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      InstallerUrl = $Uri2
      ProductCode  = "Freedom $($Context.CurrentState.Version)"
    }
    # Mode
    $Context.CurrentState.Mode = $true
  } catch {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "${Uri2} doesn't exist, fallback to ${Uri1}"
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      InstallerUrl    = $Uri1
      InstallerSha256 = $Context.CurrentState.InstallerSha256
      ProductCode     = "Freedom $($Context.CurrentState.Version)"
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
  # InstallerSha256
  $Context.CurrentState.InstallerSha256 = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash

  try {
    $Uri2 = "https://cdn.freedom.to/installers/win/FreedomSetup-$($Context.CurrentState.Version).exe"
    $null = Invoke-WebRequest -Uri $Uri2 -Method Head
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      InstallerUrl = $Uri2
      ProductCode  = "Freedom $($Context.CurrentState.Version)"
    }
    # Mode
    $Context.CurrentState.Mode = $true
  } catch {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "${Uri2} doesn't exist, fallback to ${Uri1}"
    # Installer
    $Context.CurrentState.Installer += [ordered]@{
      InstallerUrl    = $Uri1
      InstallerSha256 = $Context.CurrentState.InstallerSha256
      ProductCode     = "Freedom $($Context.CurrentState.Version)"
    }
    # Mode
    $Context.CurrentState.Mode = $false
  }

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

if ([datetime]$Context.CurrentState.LastModified -le [datetime]$Context.LastState.LastModified) {
  # The Last Modified is unchanged, so let's check if the alternative installer URL exists
  if ($Context.LastState.Mode -eq $true) {
    # If the alternative installer URL exists, don't fallback to the main one
    Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest"
    return
  } else {
    # Version
    $Context.CurrentState.Version = $Context.LastState.Version
    # InstallerSha256
    $Context.CurrentState.InstallerSha256 = $Context.LastState.InstallerSha256

    try {
      $Uri2 = "https://cdn.freedom.to/installers/win/FreedomSetup-$($Context.CurrentState.Version).exe"
      $null = Invoke-WebRequest -Uri $Uri2 -Method Head
      # Installer
      $Context.CurrentState.Installer += [ordered]@{
        InstallerUrl = $Uri2
        ProductCode  = "Freedom $($Context.CurrentState.Version)"
      }
      # Mode
      $Context.CurrentState.Mode = $true

      # Case 2: The Last Modified is unchanged, but an alternative installer URL is detected
      Write-DumplingsTaskLog -Context $Context -Level Info -Message 'An alternative installer URL is detected'
      Show-DumplingsTaskState -Context $Context
      Write-DumplingsTaskState -Context $Context
      return
    } catch {
      # Case 3: The Last Modified is unchanged, and the alternative installer URL doesn't exist
      return
    }
  }
} else {
  # The Last Modified has changed, but there is a chance that the hash is actually unchanged, so let's check it
  $InstallerFile = Get-TempFile -Uri $Uri1
  # Version
  $Context.CurrentState.Version = $InstallerFile | Read-ProductVersionFromExe
  # InstallerSha256
  $Context.CurrentState.InstallerSha256 = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash

  if ($Context.CurrentState.InstallerSha256 -eq $Context.LastState.InstallerSha256) {
    Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The Last Modified has changed, but the SHA256 is not'

    if ($Context.LastState.Mode -eq $true) {
      # Case 4: The Last Modified has changed, but the SHA256 is not, and the alternative installer URL already exists
      Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest"

      # Installer
      $Context.CurrentState.Installer = $Context.LastState.Installer
      # Mode
      $Context.CurrentState.Mode = $true

      Write-DumplingsTaskState -Context $Context
      return
    } else {
      try {
        # Case 5: The Last Modified has changed, but the SHA256 is not, while an alternative installer URL is detected
        $Uri2 = "https://cdn.freedom.to/installers/win/FreedomSetup-$($Context.CurrentState.Version).exe"
        $null = Invoke-WebRequest -Uri $Uri2 -Method Head
        # Installer
        $Context.CurrentState.Installer += [ordered]@{
          InstallerUrl = $Uri2
          ProductCode  = "Freedom $($Context.CurrentState.Version)"
        }
        # Mode
        $Context.CurrentState.Mode = $true

        Write-DumplingsTaskLog -Context $Context -Level Info -Message 'An alternative installer URL is detected'
        Show-DumplingsTaskState -Context $Context
        Write-DumplingsTaskState -Context $Context
        return
      } catch {
        # Case 6: The Last Modified has changed, but the SHA256 is not, and the alternative installer URL doesn't exist
        # Installer
        $Context.CurrentState.Installer += [ordered]@{
          InstallerUrl    = $Uri1
          InstallerSha256 = $Context.CurrentState.InstallerSha256
          ProductCode     = "Freedom $($Context.CurrentState.Version)"
        }
        # Mode
        $Context.CurrentState.Mode = $false

        Write-DumplingsTaskState -Context $Context
        return
      }
    }
  } else {
    Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Both the Last Modified and the SHA256 have changed'

    try {
      # The Last Modified and the SHA256 have changed, while the alternative installer URL exists
      $Uri2 = "https://cdn.freedom.to/installers/win/FreedomSetup-$($Context.CurrentState.Version).exe"
      $null = Invoke-WebRequest -Uri $Uri2 -Method Head
      # Installer
      $Context.CurrentState.Installer += [ordered]@{
        InstallerUrl = $Uri2
        ProductCode  = "Freedom $($Context.CurrentState.Version)"
      }
      # Mode
      $Context.CurrentState.Mode = $true
    } catch {
      # The Last Modified and the SHA256 have changed, but the alternative installer URL doesn't exist
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "${Uri2} doesn't exist, fallback to ${Uri1}"
      # Installer
      $Context.CurrentState.Installer += [ordered]@{
        InstallerUrl    = $Uri1
        InstallerSha256 = $Context.CurrentState.InstallerSha256
        ProductCode     = "Freedom $($Context.CurrentState.Version)"
      }
      # Mode
      $Context.CurrentState.Mode = $false
    }
  }

  $TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
  switch -Regex ($TaskUpdate.StatusFlags -join '|') {
    # Case 8: The installer URL has changed
    'Changed|Updated|Rollbacked' {
      Show-DumplingsTaskState -Context $Context
      Write-DumplingsTaskState -Context $Context
      Send-DumplingsTaskMessage -Context $Context -FollowLog
    }
    # Case 9: The Last Modified, the SHA256 and the version have changed
    'Updated|Rollbacked' {
      Submit-DumplingsTaskManifest -Context $Context
    }
    # Case 7: The Last Modified and the SHA256 have changed, but the version is not
    Default {
      Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The Last Modified and the SHA256 have changed, but the version is not'
      Show-DumplingsTaskState -Context $Context
      Write-DumplingsTaskState -Context $Context
      Send-DumplingsTaskMessage -Context $Context -FollowLog
      Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions @{ IgnorePRCheck = $true }
    }
  }
}
