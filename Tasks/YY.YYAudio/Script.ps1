param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.yy.com/yyweb/download/getLink?id=153'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.url
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+){3,})').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
