param($Context)

$Prefix = 'https://www.terminalworks.com/remote-desktop-printing/downloads'
$Object1 = Invoke-WebRequest -Uri $Prefix | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.SelectSingleNode('//a[@class="tsd-btn" and contains(@href, ".exe") and contains(@href, "TSPrint_server")]').Attributes['href'].Value
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ReleaseNotesTitleNode = $Object1.SelectSingleNode("//h2[contains(text(), '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseTimeNode = $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::span[1]')
      if ($ReleaseTimeNode -and $ReleaseTimeNode.InnerText -match '(\d{1,2}/\d{1,2}/20\d{2})') {
        # ReleaseTime
        $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Matches[1], 'MM/dd/yyyy', $null).ToString('yyyy-MM-dd')

        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseTimeNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime (en-US) for version $($Context.CurrentState.Version)"

        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
