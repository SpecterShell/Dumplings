param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/getpaseo/paseo/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name -match 'Setup' -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name -match 'Setup' -and $_.name.Contains('arm64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Object1.body) {
      $ReleaseNotesDocument = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $FilteredNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'blockquote' -and $Node.InnerText -match 'Download the latest Nightly') { continue }
        $Node
      }
      $ReleaseNotesText = $FilteredNodes | Get-TextContent | Format-Text
      if ($ReleaseNotesText.Length -gt 10000) {
        # Drop the collapsible <details> full changelog when the body exceeds the 10000-character manifest limit.
        $SummaryNodes = @($FilteredNodes | Where-Object { $_.Name -ne 'details' })
        $SummaryText = $SummaryNodes | Get-TextContent | Format-Text
        if (-not [string]::IsNullOrWhiteSpace($SummaryText) -and $SummaryText.Length -le 10000) {
          $ReleaseNotesText = $SummaryText
        }
      }
      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotesText) -and $ReleaseNotesText.Length -le 10000) {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesText
        }
      }
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $null = Register-DumplingsTaskIce -Context $Context -GitHubRelease $Object1 -CurrentState $TaskUpdate.CandidateState
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
