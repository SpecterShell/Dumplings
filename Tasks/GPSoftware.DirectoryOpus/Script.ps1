param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.gpsoft.com.au/endpoints/curVersion.php'

# Version
$Context.CurrentState.Version = $Object1.display

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl -Uri "https://www.gpsoft.com.au/endpoints/download.php?new=$($Context.CurrentState.Version)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $null
    }

    $Object2 = Invoke-RestMethod -Uri 'https://resource.dopus.com/c/new-releases/28.json'

    if ($ReleaseNotesUrlObject = $Object2.topic_list.topics.Where({ $_.title.Contains($Context.CurrentState.Version) }, 'First')) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $ReleaseNotesUrlObject[0].created_at.ToUniversalTime()

      # ReleaseNotesUrl
      $Context.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = "https://resource.dopus.com/t/$($ReleaseNotesUrlObject[0].slug)/$($ReleaseNotesUrlObject[0].id)"
      }

      $Object3 = Invoke-RestMethod -Uri "https://resource.dopus.com/t/$($ReleaseNotesUrlObject[0].slug)/$($ReleaseNotesUrlObject[0].id).json"
      $ReleaseNotesObject = $Object3.post_stream.posts[0].cooked | ConvertFrom-Html

      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject.SelectNodes('/h3[1]|/h3[1]/following-sibling::node()') | Get-TextContent | Format-Text
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
