param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://ota.ifpserver.com/resources/maxhub-share?agent=d'
}

# Version
$Context.CurrentState.Version = [regex]::Match((Get-RedirectedUrls -Uri $Context.CurrentState.Installer[0].InstallerUrl -Method GET -UserAgent $DumplingsBrowserUserAgent | Select-Object -Last 1), '(\d+\.\d+\.\d+\.\d+_\d+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
