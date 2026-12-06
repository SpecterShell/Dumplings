param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://go.microsoft.com/fwlink/?linkid=2099065'
# x64
$Object2 = Invoke-RestMethod -Uri 'https://go.microsoft.com/fwlink/?linkid=2098963'
# arm64
$Object3 = Invoke-RestMethod -Uri 'https://go.microsoft.com/fwlink/?linkid=2099066'

if (@(@($Object1, $Object2, $Object3) | Sort-Object -Property { $_.version } -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.version)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.version)"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: $($Object3.version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object3.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
