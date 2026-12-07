param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.highmotionsoftware.com/upd/imwatcher/version' | Read-ResponseContent

# Version
$Context.CurrentState.Version = $Object1.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://www.highmotionsoftware.com/download/imwatcher/file/imwatcher-setup.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.highmotionsoftware.com/download-center/imwatcher' | ConvertFrom-Html

    if ($Object2.SelectSingleNode('//strong[text()="Version:"]/following-sibling::text()').InnerText.Trim() -eq $TaskUpdate.CandidateState.RealVersion) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $Object2.SelectSingleNode('//strong[text()="Date:"]/following-sibling::text()').InnerText.Trim() | Get-Date -Format 'yyyy-MM-dd'
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($TaskUpdate.CandidateState.Version)"
    }

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//p[contains(./b/text(), 'ImWatcher v$($TaskUpdate.CandidateState.RealVersion)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not ($Node.Name -eq 'p' -and $Node.InnerText.Contains('ImWatcher v')); $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
