param($Context)

# x64
$Object1 = Invoke-RestMethod -Uri 'https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/windows_amd64.json'
$VersionX64 = $Object1.version
# arm64
$Object2 = Invoke-RestMethod -Uri 'https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/windows_arm64.json'
$VersionArm64 = $Object2.version

if ($VersionX64 -ne $VersionArm64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: ${VersionX64}, arm64: ${VersionArm64}"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object2.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # ReleaseNotesUrl (en-US)
  $TaskUpdate.CandidateState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = 'https://antigravity.google/docs/changelog/?tab=cli'
  }

  try {
    Import-DumplingsPlugin 'Browser.Playwright'
    $ReleaseNotesHtml = Use-PlaywrightPage -Stealth -Headless {
      param($Page)

      $null = Open-PlaywrightPage -Page $Page -Uri 'https://antigravity.google/docs/changelog/?tab=cli'
      Read-PlaywrightLocator -Page $Page -Selector "xpath=//div[@id='panel-cli']//div[contains(@class, 'rn-version-col')][.//a[normalize-space(.)='v$($TaskUpdate.CandidateState.Version)']]/following-sibling::div[contains(@class, 'rn-card')]" -Optional -TimeoutMilliseconds 10000
    }
    $ReleaseNotesObject = if ($ReleaseNotesHtml) { $ReleaseNotesHtml | ConvertFrom-Html }

    if ($ReleaseNotesObject) {
      $ReleaseNotes = $ReleaseNotesObject | Get-TextContent | Format-Text
      if ($ReleaseNotes.Length -gt 10000) {
        $SummaryNodes = $ReleaseNotesObject.SelectNodes(".//*[contains(@class, 'rn-headline') or contains(@class, 'rn-summary')]")
        if ($SummaryNodes) {
          $ReleaseNotes = $SummaryNodes | Get-TextContent | Format-Text
        }
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
