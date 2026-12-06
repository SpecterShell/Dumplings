param($Context)

$Prefix = 'https://ingenico.com/apac/resources/ingenico-usb-driver-application-and-installation-guide'
$Page = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'nullsoft'
  InstallerUrl        = Join-Uri $Prefix $Page.Links.Where({ try { $_.href -match 'IngenicoUSBDrivers' -and $_.href -match 'setup' -and $_.href.EndsWith('.zip') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
