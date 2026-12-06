param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://swupdate.sparklabs.com/appcast/win/release/viscosity/'

# Version
$Context.CurrentState.Version = $Object1.update.app.info.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.update.app.info.updateUrl | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.update.app.info.publishedDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri $Object1.update.app.info.releaseNotesLink | ConvertFrom-Html

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.SelectSingleNode('//div[@class="release-notes-list"]') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
