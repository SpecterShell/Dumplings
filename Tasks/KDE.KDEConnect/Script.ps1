param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://kdeconnect.kde.org/download.html'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '/(\d+\.\d+\.\d+)/').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Object2 = Invoke-RestMethod -Uri "${InstallerUrl}.sha256"

  # InstallerSha256
  $Context.CurrentState.Installer[0]['InstallerSha256'] = $Object2.Split()[0].ToUpper()
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
