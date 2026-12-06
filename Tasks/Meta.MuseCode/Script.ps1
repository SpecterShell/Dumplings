param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.meta.ai/muse-code/channels/muse-stable'
$Object2 = Invoke-RestMethod -Uri $Object1.manifest_url

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'portable'
  InstallerUrl  = $Object2.artifacts.x86_windows.url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'portable'
  InstallerUrl  = $Object2.artifacts.aarch64_windows.url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ReleaseNotesDocument = Invoke-WebRequest -Uri 'https://dev.meta.ai/docs/muse-code/changelog' | ConvertFrom-Html
    $ReleaseNotesTitleNode = $ReleaseNotesDocument.SelectSingleNode("//article//h2[normalize-space(.)='$($Context.CurrentState.Version -replace '-.*$')']")
    if ($ReleaseNotesTitleNode) {
      # Remove prefice of <li> elements
      $ReleaseNotesDocument.SelectNodes('//article//li/span[2]/preceding-sibling::span[1]').ForEach({ $_.Remove() })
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
