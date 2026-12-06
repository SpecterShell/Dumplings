param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://download.max.ru/win/release/update.xml'

# Version
$Context.CurrentState.Version = $Object1.enclosure.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.enclosure.url.Replace('//download2.max.ru/', '//download.max.ru/')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
