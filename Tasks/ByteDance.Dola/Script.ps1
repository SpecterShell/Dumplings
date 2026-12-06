param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.dola.com/service/settings/v3/?device_platform=web&brand=cici&aid=582465'
# $Object1 = Invoke-RestMethod -Uri 'https://www.dola.com/service/settings/v3/?device_platform=web&brand=dola&aid=582478'

# Version
$Context.CurrentState.Version = $Object1.data.settings.saman_update_address.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://www.dola.com/download-desktop/cdn_obj/cici_pc/$($Context.CurrentState.Version)/Dola_installer_$($Context.CurrentState.Version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.settings.saman_update_address.release_note | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
