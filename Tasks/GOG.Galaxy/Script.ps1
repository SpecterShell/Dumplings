param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://remote-config.gog.com/components/webinstaller?component_version=2.0.0'

# Version
$Context.CurrentState.Version = $Object1.content.windows.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.content.windows.downloadLink
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
