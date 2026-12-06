param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://cdn.pdffiller.com/desktop-win/pdfFiller-appcast.xml'

# Version
$Context.CurrentState.Version = $Object1.item.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.item.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
