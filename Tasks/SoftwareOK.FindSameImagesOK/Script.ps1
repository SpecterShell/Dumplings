param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.softwareok.com/?seite=Freeware/Find.Same.Images.OK/Autoupdate'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'Current version: (\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = 'https://www.softwareok.com/Download/Find.Same.Images.OK_Installer.zip'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = 'https://www.softwareok.com/Download/Find.Same.Images.OK_Installer_x64.zip'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.softwareok.com/?seite=Freeware/Find.Same.Images.OK/History' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//b[contains(text(), 'New in version $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match(
        $ReleaseNotesTitleNode.InnerText,
        '(\d{1,2}\W+[a-zA-Z]+\W+20\d{2})'
      ).Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not $Node.InnerText.Contains('Back to Find.Same.Images.OK description') -and -not $Node.InnerText.Contains('New in version'); $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
