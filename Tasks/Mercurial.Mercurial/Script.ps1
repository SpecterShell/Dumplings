param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.mercurial-scm.org/release/windows/latest.dat' | ConvertFrom-Csv -Header @('Identifier', 'Version', 'Platform', 'InstallerUrl', 'Description') -Delimiter "`t"

if (@($Object1.Version | Sort-Object -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Message "Versions: $($Object1.Version | Sort-Object -Unique | Join-String -Separator ', ')"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object1.Version | Sort-Object -Property { [ChunkVersion]($_) } -Bottom 1

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.Where({ $_.InstallerUrl.Contains('x86') -and $_.InstallerUrl.EndsWith('.exe') }, 'Last')[-1].InstallerUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.Where({ $_.InstallerUrl.Contains('x64') -and $_.InstallerUrl.EndsWith('.exe') }, 'Last')[-1].InstallerUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  InstallerUrl  = $Object1.Where({ $_.InstallerUrl.Contains('x86') -and $_.InstallerUrl.EndsWith('.msi') }, 'Last')[-1].InstallerUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $Object1.Where({ $_.InstallerUrl.Contains('x64') -and $_.InstallerUrl.EndsWith('.msi') }, 'Last')[-1].InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
