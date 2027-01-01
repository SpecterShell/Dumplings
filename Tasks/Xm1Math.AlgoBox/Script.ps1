param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.xm1math.net/algobox/download.html'
$Match = [regex]::Match($Object1.Content, 'assets/files/Algobox_(\d+(?:\.\d+)+)_Win_x64\.msi')

# Version
$Context.CurrentState.Version = $Match.Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = "https://www.xm1math.net/algobox/$($Match.Value)"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  $Context.InstallerFiles[$Update.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Update.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $Update.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.xm1math.net/algobox/changelog.html' | ConvertFrom-Html
    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[contains(text(), '-> $($Update.CandidateState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (fr-FR)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'fr-FR'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (fr-FR) for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
