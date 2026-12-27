param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://updatesservice-p-xx-ue1.bluebeam.com/api/ProductUpdates' -Method Post -Body (
  @{
    Version = $Context.Status.Contains('New') ? '21.1.0' : $Context.LastState.Version
    Is32Bit = $false
  } | ConvertTo-Json -Compress
) -ContentType 'application/json; charset=utf-8'

# Version
$Context.CurrentState.Version = $Object1.update.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://downloads.bluebeam.com/software/downloads/$($Context.CurrentState.Version)/MSIBluebeamRevu$($Context.CurrentState.Version)x64.zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object1.update.releaseNote | ConvertFrom-Html | Get-TextContent | Format-Text
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
  }
  'Updated' {
    # Avoid downloading the installer twice when handling sub module
    $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl

    Submit-DumplingsTaskManifest -Context $Context

    try {
      # Also submit manifests for sub module
      Write-DumplingsTaskLog -Context $Context -Level Info -Message "Handling $($Context.Config.WinGetIdentifierModule)..."
      $ModuleState = Copy-DumplingsTaskConfiguration $Context.CurrentState
      $ModuleState.Locale = @()

      $InstallerFileExtracted = New-TempFolder
      7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'BluebeamOCR x64 21.msi' | Out-Host
      $InstallerFile2 = Join-Path $InstallerFileExtracted 'BluebeamOCR x64 21.msi'
      # Version
      Import-DumplingsPlugin 'Installer.MSI'
      $ModuleState.Version = $InstallerFile2 | Read-ProductVersionFromMsi

      Submit-DumplingsTaskManifest -Context $Context -CurrentState $ModuleState -SubmissionOptions @{
        WinGetIdentifier = $Context.Config.WinGetIdentifierModule
        IgnorePRCheck    = $true
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }
  }
}
