param($Context)

$ExportAzulZuluBuilds = Get-DumplingsTaskExport -From '#Azul.Zulu' -Key 'AzulZuluBuilds'

$Object1 = $ExportAzulZuluBuilds | Where-Object -FilterScript { $_.distro_version[0] -eq 24 -and $_.name.Contains('jdk') -and -not $_.name.Contains('fx') -and $_.name.Contains('x64') } | Sort-Object -Property { [ChunkVersion]($_.distro_version -join '.') } -Bottom 1

# Version
$Context.CurrentState.Version = $Object1.distro_version -join '.'

# RealVersion
$Context.CurrentState.RealVersion = $Object1.distro_version[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.download_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
