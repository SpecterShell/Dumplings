param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.urbackup.org/download.html'

# Installer
$Context.CurrentState.Installer += $InstallerEXE = [ordered]@{
  InstallerType = 'nullsoft'
  InstallerUrl  = 'https:' + $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('Server') } catch {} }, 'First')[0].href | ConvertTo-UnescapedUri
}
$VersionEXE = [regex]::Match($InstallerEXE.InstallerUrl, '(\d+(\.\d+)+)').Groups[1].Value

$Context.CurrentState.Installer += $InstallerMSI = [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = 'https:' + $Object1.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.href.Contains('Server') } catch {} }, 'First')[0].href | ConvertTo-UnescapedUri
}
$VersionMSI = [regex]::Match($InstallerMSI.InstallerUrl, '(\d+(\.\d+)+)').Groups[1].Value

if ($VersionEXE -ne $VersionMSI) {
  Write-DumplingsTaskLog -Context $Context -Message "EXE version: ${VersionEXE}"
  Write-DumplingsTaskLog -Context $Context -Message "MSI version: ${VersionMSI}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionEXE

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.urbackup.org/server_changelog.html' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[contains(text(), '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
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
