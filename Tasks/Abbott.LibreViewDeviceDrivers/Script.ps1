param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.libreview.io/config' -Method Post -Body '{"country":"US"}' -ContentType 'application/json'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri 'https://www.libreview.com/support' $Object1.data.lddManifest.windows.urls.update
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
