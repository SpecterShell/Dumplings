param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/520jiyue/RufeShell/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

if ($Context.CurrentState.Version -notmatch '^[0-9]+(\.[0-9]+)*$') {
  throw 'The latest release tag does not provide a numeric version.'
}

# Installer
foreach ($Architecture in @('x64', 'arm64')) {
  $Asset = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name -match 'windows' -and $_.name.Contains($Architecture) -and $_.name -match 'setup' -and $_.name -notmatch 'portable|update' }, 'First')[0]
  if (-not $Asset) {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No Windows $($Architecture) setup asset for version $($Context.CurrentState.Version)"
    continue
  }
  $Context.CurrentState.Installer += [ordered]@{
    Architecture  = $Architecture
    InstallerType = 'nullsoft'
    InstallerUrl  = $Asset.browser_download_url | ConvertTo-UnescapedUri
  }
}

if (-not $Context.CurrentState.Installer) {
  throw 'The latest release does not provide a Windows setup installer.'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # Every release body only describes the platforms and the published files, so link to it
  # instead of publishing the same text as ReleaseNotes for each version.
  # ReleaseNotesUrl (en-US)
  $Context.CurrentState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = [string]$Object1.html_url
  }
  # ReleaseNotesUrl (zh-CN)
  $Context.CurrentState.Locale += [ordered]@{
    Locale = 'zh-CN'
    Key    = 'ReleaseNotesUrl'
    Value  = [string]$Object1.html_url
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
