param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://downloads.gonitro.com/rss_feed/windows/14/retail/pro.rss'

# Version
$Context.CurrentState.Version = $Object1.enclosure.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = "https://downloads.gonitro.com/professional_$($Context.CurrentState.Version)/en/retail/nitro_pro14_ba_x64.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.pubDate | Get-Date -AsUTC

    $ReleaseNotesObject = $Object1.description.'#cdata-section' | ConvertFrom-Html
    if ($ReleaseTimeNode = $ReleaseNotesObject.SelectSingleNode('/html/body/*[contains(., "Release Date")]')) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseTimeNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject.SelectSingleNode('/html/body') | Get-TextContent | Format-Text
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
