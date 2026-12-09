param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.onsip.com/app/download'
$Object2 = $Object1.Links.Where({ try { $_.OuterHtml.Contains('OnSIP for Windows v') } catch {} }, 'First')[0]

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.OuterHtml, 'v(\d+(?:\.\d+)+)').Groups[1].Value

$Object3 = Invoke-WebRequest -Uri $Object2.href | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = [regex]::Match($Object3.SelectSingleNode('//meta[@http-equiv="refresh"]').Attributes['content'].Value, 'url=(.+)').Groups[1].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = 'https://www.onsip.com/app/release-notes/all'
    }

    $ReleaseNotesUrl = "https://www.onsip.com/app/release-notes/version-$($TaskUpdate.CandidateState.Version)-desktop"
    $Response = Invoke-WebRequest -Uri $ReleaseNotesUrl -SkipHttpErrorCheck
    if ($Response.StatusCode -eq 200) {
      $Object4 = $Response | ConvertFrom-Html

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object4.SelectSingleNode('//div[contains(@class, "post-body")]') | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $ReleaseNotesUrl
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version) (HTTP $($Response.StatusCode))"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
