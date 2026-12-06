param($Context)

$DownloadPage = 'https://www.deedreaderpro.com/download'
$Object1 = Invoke-WebRequest -Uri $DownloadPage

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = Join-Uri $DownloadPage $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href -match 'DeedReaderPro' } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:_\d+)+)').Groups[1].Value.Replace('_', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
