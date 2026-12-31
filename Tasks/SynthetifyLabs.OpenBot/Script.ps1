param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/openbot-hub/openbot/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    # LicenseUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'LicenseUrl'
      Value  = 'https://github.com/openbot-hub/openbot/blob/HEAD/LICENSE'
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = 'https://openbot.run/changelog'
    }

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
    $ReleaseNotesArticleNode = $Object2.SelectSingleNode("//article[contains(@id, '$($TaskUpdate.CandidateState.Version.Replace('.', '-'))')]")
    if ($ReleaseNotesArticleNode) {
      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl + '#' + $ReleaseNotesArticleNode.Attributes['id'].Value
      }

      # ReleaseNotes (en-US)
      $ReleaseNotesGroups = @($ReleaseNotesArticleNode.SelectNodes(".//section[contains(@class, 'changelog-group')]"))
      $ReleaseNotesObjects = foreach ($Object3 in $ReleaseNotesGroups) {
        ($Object3.SelectSingleNode('.//h3') | Get-TextContent) -replace '\d+$'
        $Object3.SelectNodes('.//li') | Get-TextContent
      }
      $ReleaseNotesText = $ReleaseNotesObjects | Format-Text
      if ($ReleaseNotesText.Length -gt 10000) {
        $ReleaseNotesObjects = foreach ($Object3 in $ReleaseNotesGroups) {
          $GroupTitle = ($Object3.SelectSingleNode('.//h3') | Get-TextContent) -replace '\d+$'
          if ($GroupTitle -match '^\s*Fixed\s*$') { continue }
          $GroupTitle
          $Object3.SelectNodes('.//li') | Get-TextContent
        }
        $ReleaseNotesText = $ReleaseNotesObjects | Format-Text
      }
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesText
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
