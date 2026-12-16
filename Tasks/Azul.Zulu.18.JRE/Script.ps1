param($Context)

$ExportAzulZuluBuilds = Get-DumplingsTaskExport -From '#Azul.Zulu' -Key 'AzulZuluBuilds'

$Object1 = $ExportAzulZuluBuilds | Where-Object -FilterScript { $_.distro_version[0] -eq 18 -and $_.name.Contains('jre') -and -not $_.name.Contains('fx') -and $_.name.Contains('i686') } | Sort-Object -Property { [ChunkVersion]($_.distro_version -join '.') } -Bottom 1

# Version
$Context.CurrentState.Version = $Object1.distro_version -join '.'

# RealVersion
$Context.CurrentState.RealVersion = $Object1.distro_version[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.download_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
