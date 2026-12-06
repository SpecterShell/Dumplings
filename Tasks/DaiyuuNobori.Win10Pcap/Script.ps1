param($Context)

$Prefix = 'https://www.win10pcap.org/download/'

$Object1 = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href.EndsWith('.msi') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, 'v(\d+(?:[.-]\d+)+)').Groups[1].Value.Replace('-', '.')

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = $Object1 | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h4[contains(text(), 'Win10Pcap Update Information')]/following::strong[contains(text(), 'Win10Pcap $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
