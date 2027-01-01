param($Context)

$InstallerUrl = 'https://installer.tresorit.com/Tresorit.exe'
$Response = Invoke-WebRequest -Uri $InstallerUrl -Method Head

# Version
$Context.CurrentState.Version = [string]($Response.Headers['x-ms-meta-Version'] | Select-Object -First 1)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'exe'
  InstallerUrl  = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $LastModified = [string]($Response.Headers['Last-Modified'] | Select-Object -First 1)
    if ($LastModified) {
      $Update.CandidateState.ReleaseTime = [datetimeoffset]::Parse($LastModified, [cultureinfo]::InvariantCulture).UtcDateTime
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Article = (Invoke-RestMethod -Uri 'https://support.tresorit.com/api/v2/help_center/en-us/articles/216468577.json').article
    $Html = $Article.body | ConvertFrom-Html
    $VersionHeader = $Html.SelectSingleNode("//p[strong[normalize-space(.)='$($Update.CandidateState.Version)']]")
    $NotesList = if ($VersionHeader) { $VersionHeader.SelectSingleNode('following-sibling::ul[1]') } else { $null }
    if ($NotesList) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $NotesList | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Article.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
