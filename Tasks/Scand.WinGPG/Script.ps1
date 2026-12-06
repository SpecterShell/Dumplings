param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://scand.com/products/wingpg/'
$Link = $Object1.Links | Where-Object -FilterScript { try { $_.href.EndsWith('.exe') -and $_.href -match 'WinGPG' -and $_.href -match 'setup' } catch {} } |
  Sort-Object -Property { [version]([regex]::Match($_.href, '(\d+(?:\.\d+)+)').Groups[1].Value) } -Bottom 1

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Link.href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
