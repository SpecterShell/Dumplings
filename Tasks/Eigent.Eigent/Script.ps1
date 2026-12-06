param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/eigent-ai/eigent/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name -match 'setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # ReleaseNotesUrl (en-US)
  $Context.CurrentState.Locale += [ordered]@{
    Locale = $Context.Config.Ice.Locale
    Key    = 'ReleaseNotesUrl'
    Value  = $Object1.html_url
  }

  $null = Register-DumplingsTaskIce -Context $Context -Target @{
    PackageIdentifier = $Context.Config.WinGetIdentifier
    PackageVersion    = $Context.CurrentState.Version
    SourceVersion     = $Context.CurrentState.Version
    PackageLocale     = $Context.Config.Ice.Locale
  } -Lookup @{ Tag = $Object1.tag_name } -Response $Object1
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
