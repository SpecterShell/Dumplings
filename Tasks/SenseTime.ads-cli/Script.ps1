param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.sensecore.cn/help/docs/cloud-foundation/storage/ads'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Object1.Links.Where({ try { $_.href.EndsWith('.tar.gz') -and $_.href -match 'ads-cli' } catch {} }, 'First')[0].href 'ads-cli.exe'
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
