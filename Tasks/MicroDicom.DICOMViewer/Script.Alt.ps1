param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.microdicom.com/customers/latestVersion.php'

# Version
$Context.CurrentState.Version = $Object1.latest

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('.')[0..1] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://www.microdicom.com/downloads/Software/MicroDicom-$($Context.CurrentState.RealVersion)-win32.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://www.microdicom.com/downloads/Software/MicroDicom-$($Context.CurrentState.RealVersion)-x64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.microdicom.com/dicom-viewer/history.html' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[@itemprop='articleBody']/*[text()='$($Context.CurrentState.RealVersion)']")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2' -and $Node.InnerText -notmatch '^\d+(?:\.\d+)+$'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
