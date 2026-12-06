param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://dl.movavi.com/content/wi/resources/release/movavi/ssm/ssm_win_x64/resources/config.json'

# Version
$Context.CurrentState.Version = $Object1.data.Product.version.DefaultValue

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.Installers.Where({ $_.id.DefaultValue -eq 'slideshowmaker' })[0].url.DefaultValue
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
