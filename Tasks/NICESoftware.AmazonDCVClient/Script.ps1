param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Global:DumplingsStorage.NICESoftwareDownloadPage.Links.Where({ try { $_.href.EndsWith('.msi') -and $_.href.Contains('nice-dcv-client') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+-\d+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://docs.aws.amazon.com/dcv/latest/userguide/doc-history-release-notes.html' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//tr[contains(./td[1], 'nice-dcv-client (Windows): $($Context.CurrentState.Version.Split('-')[1])')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectSingleNode('./td[2]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
