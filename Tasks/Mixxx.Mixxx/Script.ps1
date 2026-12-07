param($Context)

$Object1 = Invoke-GitHubApi -Uri "https://api.github.com/repos/mixxxdj/mixxx/releases/latest"

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

$Object2 = Invoke-RestMethod -Uri "https://downloads.mixxx.org/releases/$($Context.CurrentState.Version)/manifest.json"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.'windows-win64'.file_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object2.'windows-win64'.file_date.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = 'https://mixxx.org/news/'
    }

    $Object3 = (Invoke-RestMethod -Uri 'https://mixxx.org/feed.xml').Where({ $_.title.Contains("Mixxx $($TaskUpdate.CandidateState.Version)") }, 'First')

    if ($Object3) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object3[0].content.'#text' | ConvertFrom-Html | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object3[0].link.href
      }
    } else {
      $Object4 = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/mixxxdj/mixxx/HEAD/CHANGELOG.md' | Convert-MarkdownToHtml

      $ReleaseNotesTitleNode = $Object4.SelectSingleNode("/h2[contains(., '$($TaskUpdate.CandidateState.Version)')]")
      if ($ReleaseNotesTitleNode) {
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }

        # ReleaseNotesUrl
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Key   = 'ReleaseNotesUrl'
          Value = 'https://github.com/mixxxdj/mixxx/blob/HEAD/CHANGELOG.md#' + ($ReleaseNotesTitleNode.InnerText -replace '[^a-zA-Z0-9\-\s]+', '' -replace '\s+', '-').ToLower()
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotesUrl for version $($TaskUpdate.CandidateState.Version)"
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
