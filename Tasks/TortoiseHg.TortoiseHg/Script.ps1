param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.mercurial-scm.org/release/tortoisehg/latest.dat' | ConvertFrom-Csv -Header @('Identifier', 'Version', 'Platform', 'InstallerUrl', 'Description') -Delimiter "`t"

$InstallerObjectX86 = $Object1 | Where-Object -FilterScript { -not $_.Version.Contains('rc') -and $_.InstallerUrl.Contains('x86') -and $_.InstallerUrl.EndsWith('.msi') } | Sort-Object -Property { [ChunkVersion]($_.Version) } -Bottom 1
$InstallerObjectX64 = $Object1 | Where-Object -FilterScript { -not $_.Version.Contains('rc') -and $_.InstallerUrl.Contains('x64') -and $_.InstallerUrl.EndsWith('.msi') } | Sort-Object -Property { [ChunkVersion]($_.Version) } -Bottom 1

if (@(@($InstallerObjectX86, $InstallerObjectX64) | Sort-Object -Property { $_.Version } -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($InstallerObjectX86.Version)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($InstallerObjectX64.Version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $InstallerObjectX64.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  InstallerUrl  = $InstallerObjectX86.InstallerUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $InstallerObjectX64.InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
