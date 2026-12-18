param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://www.retouchpics.com/').Content | Get-EmbeddedJson -StartsFrom '_ROUTER_DATA =' | ConvertFrom-Json

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerUrl = $Object1.loaderData.page.initialData.downloadLink.win64
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, 'retouchpro-v(?<Version>\d+(?:\.\d+)+)-win32-x64\.exe$').Groups['Version'].Value

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
