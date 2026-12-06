param($Context)

# EXE
$Context.CurrentState.Installer += $InstallerEXE = [ordered]@{
  InstallerType = 'inno'
  InstallerUrl  = 'https://dashboard.barn.owllabs.com/products/DESKTOPAPP/download/latest/exe'
}
$VersionEXE = [regex]::Match((Get-RedirectedUrl1st -Uri $InstallerEXE.InstallerUrl), '(\d+(?:\.\d+)+\(\d+\))').Groups[1].Value

# MSIX
$Context.CurrentState.Installer += $InstallerMSIX = [ordered]@{
  InstallerType = 'msix'
  InstallerUrl  = 'https://dashboard.barn.owllabs.com/products/DESKTOPAPP/download/latest/msix'
}
$VersionMatches = [regex]::Match((Get-RedirectedUrl1st -Uri $InstallerMSIX.InstallerUrl), '((\d+(?:\.\d+)+)\((\d+)\))')
$VersionMSIX = $VersionMatches.Groups[1].Value

if ($VersionEXE -ne $VersionMSIX) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: EXE: ${VersionEXE}, MSI: ${VersionMSIX}"
  return
}

# Version
$Context.CurrentState.Version = $VersionMatches.Groups[2..3].Value -join '.'

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
