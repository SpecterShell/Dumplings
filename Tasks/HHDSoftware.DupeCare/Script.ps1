param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://dupecare.com/' | ConvertFrom-Html

# Version
$ReleaseDetailsTable = $Object1.SelectSingleNode("//table[@id='release-details-info']")
$Context.CurrentState.Version = $ReleaseDetailsTable.SelectSingleNode(".//tr[th[contains(normalize-space(), 'Version')]]/td").InnerText.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = 'https://dupecare.com/download/dupecare.exe'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = 'https://dupecare.com/download/dupecare-arm64.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $ReleaseDetailsTable.SelectSingleNode('.//time').Attributes['datetime'].Value

    try {
      $Object2 = Invoke-WebRequest -Uri 'https://hhdsoftware.com/dupecare/history' | ConvertFrom-Html

      $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[contains(., '$($Context.CurrentState.Version)')]")
      if ($ReleaseNotesTitleNode) {
        $ReleaseNotesItemNode = $ReleaseNotesTitleNode.SelectSingleNode('./ancestor::div[@class="p-vh-item"][1]')
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesItemNode.SelectNodes('.//div[@class="p-vh-item-main-title"]/following-sibling::node()') | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
