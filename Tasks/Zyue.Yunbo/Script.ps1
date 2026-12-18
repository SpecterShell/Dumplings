param($Context)

# Version and installer
$Page = Invoke-WebRequest -Uri 'https://live.zyue.wiki/download'
if ($Page.Content -notmatch 'href="(https://public\.zyue\.wiki/desktop/yunbo-setup-((\d{4}\.\d{1,2}\.\d{1,2})\.\d+\.release)-amd64\.exe)"') {
  throw 'Yunbo Windows download link not found'
}
$Context.CurrentState.Version = $Matches[2]
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Matches[1]
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
