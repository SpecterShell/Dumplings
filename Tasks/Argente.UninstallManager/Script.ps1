param($Context)

$ExportArgenteX86 = Get-DumplingsTaskExport -From '#Argente' -Key 'ArgenteX86'
$ExportArgenteX64 = Get-DumplingsTaskExport -From '#Argente' -Key 'ArgenteX64'
$ExportArgenteARM64 = Get-DumplingsTaskExport -From '#Argente' -Key 'ArgenteARM64'

# x86
$Object1 = $ExportArgenteX86.data.Where({ $_.name -eq 'Argente Uninstall Manager' -and $_.installer -eq 'uninstallmanagerx86' }, 'First')[0]
# x64
$Object2 = $ExportArgenteX64.data.Where({ $_.name -eq 'Argente Uninstall Manager' -and $_.installer -eq 'uninstallmanagerx64' }, 'First')[0]
# arm64
$Object3 = $ExportArgenteARM64.data.Where({ $_.name -eq 'Argente Uninstall Manager' -and $_.installer -eq 'uninstallmanagerarm64' }, 'First')[0]

if (@(@($Object1.version, $Object2.version, $Object3.version) | Sort-Object -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: $($Object1.version), x64: $($Object2.version), arm64: $($Object3.version)"
  return
}

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  InstallerUrl  = 'https://argenteutilities.com/en/download/uninstallmanagerx86'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = 'https://argenteutilities.com/en/download/uninstallmanagerx64'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'inno'
  InstallerUrl  = 'https://argenteutilities.com/en/download/uninstallmanagerarm64'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
