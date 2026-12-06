param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://download.dymo.com/dymo/Software/DYMO%20ID/swupdate/DZUpdate.en.xml'

# Version
$Context.CurrentState.Version = $Object1.dz_updates.desktop_sw_update.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.dz_updates.desktop_sw_update.download_url | ConvertTo-UnescapedUri | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
