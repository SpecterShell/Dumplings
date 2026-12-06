param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://goteleport.com/download/' | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//script[@id="__NEXT_DATA__"]').InnerHtml | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Object2.props.pageProps.versions[0].version

# Installer
$Asset = $Object2.props.pageProps.versions[0].assets.Where({ $_.os -eq 'windows' -and $_.arch -eq 'amd64' -and $_.description -eq 'Windows (64-bit, tsh client only)' }, 'First')[0]
$Context.CurrentState.Installer += [ordered]@{
  Architecture    = 'x64'
  InstallerUrl    = $Asset.publicUrl | ConvertTo-UnescapedUri
  InstallerSha256 = $Asset.sha256.Trim().ToUpper()
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.props.pageProps.versions[0].notesMd | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = "https://github.com/gravitational/teleport/releases"
    }

    $Object2 = Invoke-GitHubApi -Uri "https://api.github.com/repos/gravitational/teleport/releases/tags/v$($Context.CurrentState.Version)"

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.published_at.ToUniversalTime()

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object2.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
