param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://downloads.pingidentity.com/pingid/desktop/updates/updates.jwt').Split('.')[1] | ConvertFrom-Base64 | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Object1.windows64Item.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.windows64Item.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.windows64Item.pubDate | Get-Date -Format 'yyyy-MM-dd'

    $ReleaseNotesObject = $Object1.windows64Item.releaseNotes | ConvertFrom-Html
    $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode("//h3[contains(text(), '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
