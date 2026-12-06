param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.rathlev-home.de/tools/prog-e.html'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'InnoUnpacker(?:\s|&nbsp;)*(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri 'https://www.rathlev-home.de/tools/' $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('innounpacker') } catch {} }, 'First')[0].href
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
