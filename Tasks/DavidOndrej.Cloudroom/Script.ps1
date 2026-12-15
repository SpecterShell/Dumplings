param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/davidondrej/cloudroom/releases?per_page=100'
$Object1 = $Object1 | Where-Object { -not $_.prerelease -and $_.tag_name.StartsWith('gui-v') -and $_.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') }, 'First') } | Select-Object -First 1

$InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri

# Version
$Context.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl
$Context.CurrentState.Version = $InstallerFile | Read-ProductVersionFromExe

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    # ReleaseNotes
    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      # The install/update section lists download steps and checksums, not release changes.
      $ReleaseNotesBody = ($Object1.body -split '(?m)^###\s+Install or update\b')[0]
      $ReleaseNotesObject = $ReleaseNotesBody | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject.ChildNodes | Where-Object { $_.Name -notmatch '^h[1-6]$' } | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No release body for version $($Context.CurrentState.Version)"
    }

    # ReleaseNotesUrl
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
