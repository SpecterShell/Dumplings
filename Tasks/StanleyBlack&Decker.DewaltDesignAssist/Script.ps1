param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://ddawebsite-prod.azurewebsites.net/releases/Update.xml'

# Version
$Context.CurrentState.Version = $Object1.item.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://ddawebsite-prod.azurewebsites.net/releases/DEWALT_DESIGN_ASSIST.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = $Object1.item.changelog_English | ConvertTo-Https
    }

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
