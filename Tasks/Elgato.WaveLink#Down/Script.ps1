param($Context)

$ExportElgatoApps = Get-DumplingsTaskExport -From '#Elgato' -Key 'ElgatoApps'

$Object1 = $ExportElgatoApps.downloadData.'wave-link-3-win'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.fileURLs.x86_64
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object1.fileURLs.arm64
}

# Version
$Context.CurrentState.Version = [regex]::Matches($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)')[-1].Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
