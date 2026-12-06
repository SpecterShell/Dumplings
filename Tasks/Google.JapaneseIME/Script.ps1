param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://update.googleapis.com/service/update2' -Method Post -Body @'
<?xml version="1.0" encoding="UTF-8"?>
<request protocol="3.0">
  <os platform="win" version="10.0.22000" arch="x64" />
  <app appid="{ddccd2a9-025e-4142-bceb-f467b88cf830}" ap="external-stable-universal">
    <updatecheck />
  </app>
</request>
'@

# Version
$Context.CurrentState.Version = $Object1.response.app.updatecheck.manifest.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = ($Object1.response.app.updatecheck.urls.url.codebase | Select-String -Pattern 'https://dl.google.com' -Raw -SimpleMatch) + $Object1.response.app.updatecheck.manifest.packages.package.name
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
