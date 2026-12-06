param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.iclicker.com/v1/clients/bcf4b6b4-a15f-4359-8585-13fffdc75c64/check-for-update' -Method Post -Body (
  @{
    'operatingSystem' = 'WINDOWS'
    'updateCheckType' = 'LAUNCH'
    'userVersion'     = $Context.Status.Contains('New') ? '7.1.0' : $Context.LastState.Version
  } | ConvertTo-Json -Compress
) -ContentType 'application/json; charset=UTF-8'

# Version
$Context.CurrentState.Version = $Object1.details.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Object1.details.downloadUrls.WINDOWS "iClicker Cloud Installer $($Context.CurrentState.Version).msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = $Object1.details.releaseNotesUrl
    }

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//p[contains(./b, 'Cloud $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and -not ($Node.Name -eq 'p' -and $Node.SelectSingleNode('./b')); $Node = $Node.NextSibling) { $Node }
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
