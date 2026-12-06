param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.binaryfortress.com/UpdateCheck/' -Method Post -Headers @{'BFAPI-TargetProductID' = '128' } -Body (
  @{
    cpu = 64
  } | ConvertTo-Json -Compress
)

# Version
$Context.CurrentState.Version = $Object1.update.version | ConvertFrom-Base64 -Encoding 'utf-16'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri ($Object1.update.urlDownloadInstaller | ConvertFrom-Base64 -Encoding 'utf-16')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
