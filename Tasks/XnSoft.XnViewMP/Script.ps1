param($Context)

$Prefix = 'https://download.xnview.com/old_versions/XnView_MP/'

$Object1 = Invoke-WebRequest -Uri "${Prefix}?C=N;O=D;V=1;F=0"

# Installer
$Context.CurrentState.Installer += $InstallerEXE = [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = "${Prefix}$($Object1.Links.Where({ try { $_.href -like 'XnView_MP-*-win-x64.exe' } catch {} }, 'First')[0].href)"
}
$VersionEXE = [regex]::Match($InstallerEXE.InstallerUrl, 'XnView_MP-(\d+(?:\.\d+)+)-win-x64\.exe').Groups[1].Value

$Context.CurrentState.Installer += $InstallerZIP = [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = "${Prefix}$($Object1.Links.Where({ try { $_.href -like 'XnView_MP-*-win-x64.zip' } catch {} }, 'First')[0].href)"
}
$VersionZIP = [regex]::Match($InstallerZIP.InstallerUrl, 'XnView_MP-(\d+(?:\.\d+)+)-win-x64\.zip').Groups[1].Value


if ($VersionEXE -ne $VersionZIP) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: EXE: ${VersionEXE}, ZIP: ${VersionZIP}"
  return
}

# Version
$Context.CurrentState.Version = $VersionEXE

# RealVersion
$Context.CurrentState.RealVersion = "$($Context.CurrentState.Version).0"

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
