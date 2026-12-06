param($Context)

$Certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new([System.Convert]::FromBase64String($Global:DumplingsSecret.SkyGoPfx))
# United Kingdom
$Object1 = Invoke-RestMethod -Uri ($Global:DumplingsSecret.SkyGoUrl -f 'gb') -Certificate $Certificate
# Germany
$Object2 = Invoke-RestMethod -Uri ($Global:DumplingsSecret.SkyGoUrl -f 'de') -Certificate $Certificate
# Italy
$Object3 = Invoke-RestMethod -Uri ($Global:DumplingsSecret.SkyGoUrl -f 'it') -Certificate $Certificate
# Austria
$Object4 = Invoke-RestMethod -Uri ($Global:DumplingsSecret.SkyGoUrl -f 'at') -Certificate $Certificate

if (@(@($Object1, $Object2, $Object3, $Object4) | Sort-Object -Property { $_.platforms.win.version } -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Message "United Kingdom version: $($Object1.platforms.win.version)"
  Write-DumplingsTaskLog -Context $Context -Message "Germany version: $($Object2.platforms.win.version)"
  Write-DumplingsTaskLog -Context $Context -Message "Italy version: $($Object3.platforms.win.version)"
  Write-DumplingsTaskLog -Context $Context -Message "Austria version: $($Object4.platforms.win.version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object2.platforms.win.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.platforms.win.url
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'de-DE'
  InstallerUrl    = $Object2.platforms.win.url
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'it-IT'
  InstallerUrl    = $Object3.platforms.win.url
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'de-AT'
  InstallerUrl    = $Object4.platforms.win.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
