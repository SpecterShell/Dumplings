param($Context)

# x86
# $Object1 = Invoke-RestMethod -Uri 'https://update.vivaldi.com/update/1.0/win/appcast.xml'
# x64
$Object2 = Invoke-RestMethod -Uri 'https://update.vivaldi.com/update/1.0/win/appcast.x64.xml'
# arm64
$Object3 = Invoke-RestMethod -Uri 'https://update.vivaldi.com/update/1.0/win/appcast.arm64.xml'

# Version
$Context.CurrentState.Version = $Object2.enclosure.version

# if (@(@($Object1, $Object2, $Object3) | Sort-Object -Property { $_.enclosure.version } -Unique).Count -gt 1) {
if (@(@($Object2, $Object3) | Sort-Object -Property { $_.enclosure.version } -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.enclosure.version)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.enclosure.version)"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: $($Object3.enclosure.version)"
  throw 'Inconsistent versions detected'
}

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x86'
#   InstallerUrl = $Object1.enclosure.url.Replace('snapshot-auto', 'snapshot')
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.enclosure.url.Replace('snapshot-auto', 'snapshot')
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object3.enclosure.url.Replace('snapshot-auto', 'snapshot')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = $Object2.releaseNotesLink
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object4 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object4.SelectSingleNode("/html/body/h2[contains(text(), 'Changelog since')][1]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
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
