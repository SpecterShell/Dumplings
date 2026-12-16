param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://dl.eviware.com/version-update/soapui-updates-os.xml'
$Object2 = $Object1.updateDescriptor.entry.Where({ $_.targetMediaFileId -eq '1215' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object2.newVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Object1.updateDescriptor.baseUrl $Object2.fileName
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object3 = Invoke-WebRequest -Uri 'https://www.soapui.org/downloads/latest-release/release-notes/' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//h3[contains(text(), 'SoapUI Open Source $($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseTimeNode = $ReleaseNotesTitleNode.SelectSingleNode('./following-sibling::p[1]')
      if ($ReleaseTimeNode -and (ConvertTo-HtmlDecodedText -Content $ReleaseTimeNode.InnerText) -match '(\d{1,2}\W+[a-zA-Z]+\W+20\d{2})') {
        # ReleaseTime
        $TaskUpdate.CandidateState.ReleaseTime = $Matches[1] | Get-Date -Format 'yyyy-MM-dd'

        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseTimeNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime (en-US) for version $($TaskUpdate.CandidateState.Version)"

        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesTitleNode.SelectNodes('./span[1]/following-sibling::node()') | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
