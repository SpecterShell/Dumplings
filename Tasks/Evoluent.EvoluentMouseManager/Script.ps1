param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://evoluent.com/download/update.json'

# Version
$Context.CurrentState.Version = $Object1.version -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.changelog | ConvertTo-UnorderedList | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
