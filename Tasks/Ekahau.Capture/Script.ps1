param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://sw.ekahau.com/download/capture/'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.Contains('.exe') -and $_.href.Contains('Setup') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($Object1.Content, 'release date:\s*([A-Za-z]+\s+\d{1,2}(?:st|nd|rd|th), \d{4})').Groups[1].Value -replace '(\d+)(st|nd|rd|th)', '$1' | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.NSIS'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromNSIS

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://sw.ekahau.com/download/capture/setup/ReleaseNotes.html' | Read-ResponseContent | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[contains(text(), 'Version $($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'ul') { $Node }
      }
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
