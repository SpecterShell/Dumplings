param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://tortus.ai/download/'

# Installer
$Context.CurrentState.Installer += $InstallerEXE = [ordered]@{
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}
$VersionEXE = [regex]::Match($InstallerEXE.InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$Context.CurrentState.Installer += $InstallerWiX = [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = $Object1.Links.Where({ try { $_.href.EndsWith('.msi') } catch {} }, 'First')[0].href
}
$VersionWiX = [regex]::Match($InstallerWiX.InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

if ($VersionEXE -ne $VersionWiX) {
  Write-DumplingsTaskLog -Context $Context -Message "NSIS version: ${VersionEXE}"
  Write-DumplingsTaskLog -Context $Context -Message "WiX version: ${VersionWiX}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionWiX

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
