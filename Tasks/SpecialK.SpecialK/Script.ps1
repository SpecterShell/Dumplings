param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://sk-data.special-k.info/repository.json').Content | ConvertFrom-Json -AsHashtable

# Version
$Context.CurrentState.Version = $Object1.Main.Versions[0].Name

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Main.Versions[0].Installer
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.Main.Versions[0].ReleaseNotes | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
