param($Context)

$Prefix = 'https://cpbx-hilfe.deutschland-lan.de/de/direkthilfe/hilfe-downloads/downloads'
$Object1 = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ $_.href.Contains('cloud-pbx') -and $_.href.Contains('msi') }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, 'v-(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://cpbx-hilfe.deutschland-lan.de/de/grundlagen/produktneuerungen' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//table/tbody/tr/td[4]/p[contains(., '$($TaskUpdate.CandidateState.RealVersion)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (de)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'de'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (de) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
