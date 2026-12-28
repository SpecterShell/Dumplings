param($Context)

$Manifest = Invoke-RestMethod -Uri 'https://dl.godel-labs.ai/godel-gate/mdm/latest/manifest.json'

# Version
$Context.CurrentState.Version = $Manifest.version

# Installer
$Package = @($Manifest.packages | Where-Object { $_.target -eq 'windows-amd64' })[0]
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msi'
  InstallerUrl  = "https://dl.godel-labs.ai/godel-gate/mdm/$($Manifest.version)/$($Package.file)"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
