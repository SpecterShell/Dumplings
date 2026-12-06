param($Context)

$Object1 = Invoke-RestMethod 'https://workspace.refinitiv.com/Apps/ProductDownloadPage/GetPublicLatestPackageUrl' -Method Post -Body 'EIKONLIGHTWINDOWS64'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Trim()
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+){2,})').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
