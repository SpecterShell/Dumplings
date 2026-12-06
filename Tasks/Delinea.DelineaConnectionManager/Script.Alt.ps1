param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://downloads.cm.thycotic.com/LatestVersion.xml'

# Version
$Context.CurrentState.Version = $Object1.item.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.item.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # try {
  #   # ReleaseNotes (en-US)
  #   $Context.CurrentState.Locale += [ordered]@{
  #     Locale = 'en-US'
  #     Key    = 'ReleaseNotes'
  #     Value  = $Object1.item.changelog | Format-Text
  #   }
  # } catch {
  #   Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  # }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
