param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.orderingmemory.com/firmware/version.aspx' -Body @{
  ver     = $Context.Status.Contains('New') ? '9.09.092023.03' : $Context.LastState.Version
  brand   = 'crucial'
  variant = 'client'
  arch    = 'x64'
  os      = 'windows'
}

if ($Object1.status -eq 'OK') {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerUrl         = $Object1.manualURL
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "StorageExecutive-$($Context.CurrentState.Version)-windows-64bit-Setup.exe"
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
