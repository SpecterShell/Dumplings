param($Context)

$Prefix = 'https://www.eposaudio.com/en-us/software/epos-connect/'
$Object1 = curl -fsSLA $DumplingsInternetExplorerUserAgent $Prefix | Join-String -Separator "`n" | Get-EmbeddedLinks

# Installer
$Context.CurrentState.Installer += $InstallerEXE = [ordered]@{
  InstallerType = 'burn'
  InstallerUrl  = Join-Uri $Prefix $Object1.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}
$VersionEXE = [regex]::Match($InstallerEXE.InstallerUrl, '(\d+(?:\.\d+){3,})').Groups[1].Value
$VersionEXEShort = $VersionEXE.Split('.')[0..2] -join '.'

$Context.CurrentState.Installer += $InstallerWiX = [ordered]@{
  InstallerType       = 'zip'
  NestedInstallerType = 'wix'
  InstallerUrl        = Join-Uri $Prefix $Object1.Where({ try { $_.href.EndsWith('msi.zip') } catch {} }, 'First')[0].href
}
$VersionWiX = [regex]::Match($InstallerWiX.InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

if ($VersionEXEShort -ne $VersionWiX) {
  Write-DumplingsTaskLog -Context $Context -Message "EXE version: ${VersionEXE}"
  Write-DumplingsTaskLog -Context $Context -Message "WiX version: ${VersionWiX}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionEXE

$InstallerWiX['NestedInstallerFiles'] = @(
  [ordered]@{
    RelativeFilePath = "EPOSConnect_$($Context.CurrentState.Version).msi"
  }
)

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
