param($Context)

$Prefix = 'https://antigravity-hub-auto-updater-974169037036.us-central1.run.app/manifest/'

$Object1 = Invoke-RestMethod -Uri "${Prefix}latest-x64-win.yml" | ConvertFrom-Yaml

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Prefix $Object1.files[0].url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = Join-Uri $Prefix $Object1.files[0].url '../windows-arm/Antigravity-arm64.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # ReleaseNotesUrl (en-US)
  $TaskUpdate.CandidateState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = 'https://antigravity.google/docs/changelog/'
  }

  try {
    Import-DumplingsPlugin 'Browser.Playwright'
    $ReleaseNotesHtml = Use-PlaywrightPage -Stealth -Headless {
      param($Page)

      $null = Open-PlaywrightPage -Page $Page -Uri 'https://antigravity.google/docs/changelog/'
      Read-PlaywrightLocator -Page $Page -Selector "xpath=//div[@id='panel-hub']//div[contains(@class, 'rn-version-col')][.//a[normalize-space(.)='v$($TaskUpdate.CandidateState.Version)']]/following-sibling::div[contains(@class, 'rn-card')]" -Optional -TimeoutMilliseconds 10000
    }
    $ReleaseNotesObject = if ($ReleaseNotesHtml) { $ReleaseNotesHtml | ConvertFrom-Html }

    if ($ReleaseNotesObject) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # try {
  #   # ReleaseTime
  #   $TaskUpdate.CandidateState.ReleaseTime = $Object1.releaseDate | Get-Date -AsUTC
  # } catch {
  #   Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  # }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
