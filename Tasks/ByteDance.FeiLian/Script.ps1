param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://lf3-beecdn.bytetos.com/obj/ies-fe-bee/bee_prod/biz_950/bee_prod_950_bee_publish_12983.json').Where({ $_.key -eq 'windows' })[0]

# Version
$Context.CurrentState.Version = $Object1.version -replace '^V'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.link
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
