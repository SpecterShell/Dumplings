param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/stablyai/orca/releases/latest'

# Version
$Version = $Object1.tag_name -replace '^v'

# Verify both x64 and arm64 feeds match the release version so stale carry-over assets are rejected
$X64FeedAsset = $Object1.assets.Where({ $_.name -in @('stable.yml', 'latest.yml') }, 'First')[0]
$Arm64FeedAsset = $Object1.assets.Where({ $_.name -in @('stable-arm64.yml', 'latest-arm64.yml') }, 'First')[0]
if ($X64FeedAsset -and $Arm64FeedAsset) {
  $X64Feed = Invoke-RestMethod -Uri ($X64FeedAsset.browser_download_url | ConvertTo-UnescapedUri) | ConvertFrom-ElectronBuilderUpdateFeed
  $Arm64Feed = Invoke-RestMethod -Uri ($Arm64FeedAsset.browser_download_url | ConvertTo-UnescapedUri) | ConvertFrom-ElectronBuilderUpdateFeed
  if ($X64Feed.Version -cne $Version -or $Arm64Feed.Version -cne $Version) {
    throw "Inconsistent versions detected: release=$Version, x64=$($X64Feed.Version), arm64=$($Arm64Feed.Version)"
  }
}

$Context.CurrentState.Version = $Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name -match '^orca-windows-setup\.exe$' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name -match '^orca-windows-setup-arm64\.exe$' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      # Keep the generated "What's Changed" details unless the full body exceeds the 10000-character manifest cap.
      # Above the cap, stop before that auto-generated section and keep the concise feature and fix summary.
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.FirstChild; $Node; $Node = $Node.NextSibling) {
        if ($Object1.body.Length -gt 10000 -and $Node.Name -eq 'h2' -and $Node.InnerText -match "^What's Changed") {
          break
        }
        $Node
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
