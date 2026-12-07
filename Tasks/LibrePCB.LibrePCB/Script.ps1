param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/LibrePCB/LibrePCB/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://download.librepcb.org/releases/$($Context.CurrentState.Version)/librepcb-installer-$($Context.CurrentState.Version)-windows-x86_64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = 'https://librepcb.org/blog/'
    }

    $Object2 = (Invoke-RestMethod -Uri 'https://librepcb.org/blog/index.xml').Where({ $_.title.Contains($TaskUpdate.CandidateState.Version) }, 'First')

    if ($Object2) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $Object2[0].pubDate | Get-Date -AsUTC

      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $ReleaseNotesUrl = $Object2[0].link
      }

      $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object3.SelectSingleNode('//div[@class="content"]') | Get-TextContent | Format-Text
      }

    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime, ReleaseNotes (en-US) and ReleaseNotesUrl for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
