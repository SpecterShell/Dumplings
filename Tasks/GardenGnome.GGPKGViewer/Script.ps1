param($Context)

$Prefix = 'https://ggnome.com/ggpkgviewer/'
$Object1 = curl -fsSLA $DumplingsInternetExplorerUserAgent $Prefix | Join-String -Separator "`n" | Get-EmbeddedLinks

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Scope        = 'user'
  InstallerUrl = $InstallerUrlUser = Join-Uri $Prefix $Object1.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('_na') } catch {} }, 'First')[0].href
}
$VersionUser = [regex]::Match($InstallerUrlUser, '(\d+(_\d+)+)').Groups[1].Value.Replace('_', '.')

$Context.CurrentState.Installer += [ordered]@{
  Scope        = 'machine'
  InstallerUrl = $InstallerUrlMachine = Join-Uri $Prefix $Object1.Where({ try { $_.href.EndsWith('.exe') -and -not $_.href.Contains('_na') } catch {} }, 'First')[0].href
}
$VersionMachine = [regex]::Match($InstallerUrlMachine, '(\d+(_\d+)+)').Groups[1].Value.Replace('_', '.')

if ($VersionUser -ne $VersionMachine) {
  Write-DumplingsTaskLog -Context $Context -Message "User version: ${VersionUser}"
  Write-DumplingsTaskLog -Context $Context -Message "Machine version: ${VersionMachine}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionMachine

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
