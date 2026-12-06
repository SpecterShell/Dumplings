param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://bitvise.com/versions/BvSshServer'
$Object2 = [System.Text.Encoding]::UTF8.GetString($Object1.Content[4..(4 + [System.Convert]::ToUInt32([System.Convert]::ToHexString($Object1.Content[0..3]), 16) - 1)]) | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = $Object2.versions.version.ver

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.versions.version.installer
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.versions.version.minupax | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = $Object2.versions.version.releaseNotes
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//div[@id='content']//p[contains(., 'Changes in Bitvise SSH Server $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not ($Node.Name -eq 'a' -and $Node.Attributes.Contains('id')) -and $Node.Name -ne 'p'; $Node = $Node.NextSibling) { $Node }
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
