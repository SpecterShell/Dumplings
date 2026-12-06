param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Get-RedirectedUrl -Uri 'https://topazlabs.com/d/tvai/latest/win/full'
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://community.topazlabs.com/c/video-ai/video-ai-releases/69'
    }

    $Object1 = Invoke-RestMethod -Uri "${ReleaseNotesUrl}.json"
    if ($ReleaseNotesUrlObject = $Object1.topic_list.topics.Where({ $_.title.Contains($Context.CurrentState.Version -replace '(\.0+)+$') }, 'First')) {
      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl = "https://community.topazlabs.com/t/$($ReleaseNotesUrlObject[0].slug)/$($ReleaseNotesUrlObject[0].id)"
      }

      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $ReleaseNotesUrlObject[0].created_at.ToUniversalTime()

      $Object2 = Invoke-RestMethod -Uri "${ReleaseNotesUrl}.json"
      $ReleaseNotesObject = $Object2.post_stream.posts[0].cooked | ConvertFrom-Html
      $ReleaseNotesObject.SelectNodes('//*[@class="lightbox-wrapper"]').ForEach({ $_.Remove() })
      $Node = $ReleaseNotesObject.ChildNodes[0]
      $ReleaseNotesNodes = for (; $Node -and $Node.Name -ne 'hr'; $Node = $Node.NextSibling) { $Node }
      $Node = $Node.SelectSingleNode('./following-sibling::hr[1]')
      $ReleaseNotesNodes += for (; $Node; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotesUrl (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
