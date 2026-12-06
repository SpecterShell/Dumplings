param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://brightsign-builds.s3.us-east-1.amazonaws.com/web/bs-download-versions.json'

# Version
$Context.CurrentState.Version = $Object1.general.'bac-multi'.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.general.'bac-multi'.link
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.general.'bac-multi'.'release-date' | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object1.general.'bac-multi'.'release-notes'
    }

    $Object2 = (Invoke-RestMethod -Uri 'https://docs.brightsign.biz/api/v2/pages/1593245719?body-format=view').body.view.value | ConvertFrom-Html
    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//h2[contains(text(), '$($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) {
        if (-not $Node.InnerText.Contains('Download:')) {
          $Node
        }
      }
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
