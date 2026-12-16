param($Context)

$ExportAzulZuluBuilds = Get-DumplingsTaskExport -From '#Azul.Zulu' -Key 'AzulZuluBuilds'

# arm64
$Object1 = $ExportAzulZuluBuilds | Where-Object -FilterScript { $_.distro_version[0] -eq 16 -and $_.name.Contains('jdk') -and -not $_.name.Contains('fx') -and $_.name.Contains('aarch64') } | Sort-Object -Property { [ChunkVersion]($_.distro_version -join '.') } -Bottom 1
# x64
$Object2 = $ExportAzulZuluBuilds | Where-Object -FilterScript { $_.distro_version[0] -eq 16 -and $_.name.Contains('jdk') -and -not $_.name.Contains('fx') -and $_.name.Contains('x64') } | Sort-Object -Property { [ChunkVersion]($_.distro_version -join '.') } -Bottom 1

if (Compare-Object -ReferenceObject $Object1.distro_version -DifferenceObject $Object2.distro_version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: $($Object1.distro_version -join '.'), x64: $($Object2.distro_version -join '.')"
  return
}

# Version
$Context.CurrentState.Version = $Object1.distro_version -join '.'

# RealVersion
$Context.CurrentState.RealVersion = $Object1.distro_version[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object1.download_url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.download_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
