param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.walkme.com/download/'

# Installer
$Context.CurrentState.Installer += $InstallerEXE = [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('PerUserInstallers') } catch {} }, 'First')[0].href
}
$VersionEXE = [regex]::Match($InstallerEXE.InstallerUrl, '(\d+(?:\.\d+){2,})').Groups[1].Value

$Context.CurrentState.Installer += $InstallerWiX = [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = $Object1.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.href.Contains('PerMachineInstallers') } catch {} }, 'First')[0].href
}
$VersionWiX = [regex]::Match($InstallerWiX.InstallerUrl, '(\d+(?:\.\d+){2,})').Groups[1].Value

if ($VersionEXE -ne $VersionWiX) {
  Write-DumplingsTaskLog -Context $Context -Message "User version: ${VersionEXE}"
  Write-DumplingsTaskLog -Context $Context -Message "Machine version: ${VersionWiX}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionEXE

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
