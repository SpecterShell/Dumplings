param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://cloud-api.yandex.net/v1/disk/clients/win86/installer'

# x64
$Object2 = Invoke-RestMethod -Uri 'https://cloud-api.yandex.net/v1/disk/clients/win64/installer'

if (@(@($Object1, $Object2) | Sort-Object -Property { $_.version } -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.version)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.file
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.file
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
