param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://templates.oneplan.ai/oneplanconnect/version.json'

# Version
$Context.CurrentState.Version = "$($Object1.Version.Major).$($Object1.Version.Minor).$($Object1.Version.Update)"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'msi'
  InstallerUrl  = 'https://templates.oneplan.ai/OnePlanConnect/OnePlanConnect.msi'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
