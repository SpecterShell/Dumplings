param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-WinGetDeliveryOptimizationRedirectedUrl -Uri 'https://www.sonos.com/en/redir/controller_software_pc'
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+-\d+)').Groups[1].Value.Replace('-', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
