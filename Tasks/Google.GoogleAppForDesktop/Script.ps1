param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://update.googleapis.com/service/update2' -Method Post -Body @'
<?xml version="1.0" encoding="UTF-8"?>
<request protocol="3.0">
  <os platform="win" version="10.0.22000" arch="x64" />
  <app appid="{06a8089e-0b65-445d-b5c4-10b0d1b540f2}" version="" ap="ga">
    <updatecheck />
  </app>
</request>
'@

# Version
$Context.CurrentState.Version = $Object1.response.app.updatecheck.manifest.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = $Object1.response.app.updatecheck.urls.url.Where({ $_.codebase.StartsWith('https://dl.google.com/') }, 'First')[0].codebase + $Object1.response.app.updatecheck.manifest.packages.package.name
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
