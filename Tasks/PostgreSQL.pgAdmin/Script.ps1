param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.pgadmin.org/versions.json'

# Version
$Context.CurrentState.Version = $Object1.pgadmin4.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://ftp.postgresql.org/pub/pgadmin/pgadmin4/v$($Context.CurrentState.Version)/windows/pgadmin4-$($Context.CurrentState.Version)-x64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # ReleaseNotesUrl
  $TaskUpdate.CandidateState.Locale += [ordered]@{
    Key   = 'ReleaseNotesUrl'
    Value = 'https://www.pgadmin.org/news/'
  }

  try {
    $Object2 = (Invoke-RestMethod -Uri 'https://www.pgadmin.org/news.rss').Where({ $_.title.Contains('pgAdmin 4') -and $_.title.Contains("v$($TaskUpdate.CandidateState.Version)") }, 'First')

    if ($Object2) {
      $ReleaseNotesObject = $Object2[0].description | ConvertFrom-Html
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node -and -not $Node.InnerText.Contains('your copy now'); $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = ($ReleaseNotesNodes | Get-TextContent).Replace('[Read News]', '') | Format-Text
      }

      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object2[0].link | ConvertTo-Https
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotesUrl for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $ReleaseNotesUrl = "https://www.pgadmin.org/docs/pgadmin4/$($TaskUpdate.CandidateState.Version)/release_notes_$($TaskUpdate.CandidateState.Version.Replace('.', '_')).html"
    Invoke-WebRequest -Uri $ReleaseNotesUrl -Method Head | Out-Null

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
