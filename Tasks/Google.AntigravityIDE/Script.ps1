param($Context)

# x64
$Object1 = Invoke-RestMethod -Uri 'https://antigravity-ide-auto-updater-974169037036.us-central1.run.app/api/update/win32-x64-user/stable/latest'
$VersionX64 = [regex]::Match($Object1.url, '(\d+(?:\.\d+)+)').Groups[1].Value
# arm64
$Object2 = Invoke-RestMethod -Uri 'https://antigravity-ide-auto-updater-974169037036.us-central1.run.app/api/update/win32-arm64-user/stable/latest'
$VersionArm64 = [regex]::Match($Object2.url, '(\d+(?:\.\d+)+)').Groups[1].Value

if ($VersionX64 -ne $VersionArm64) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: ${VersionX64}, arm64: ${VersionArm64}"
  return
}

# Version
$Context.CurrentState.Version = $VersionX64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  Scope        = 'user'
  InstallerUrl = $Object1.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  Scope        = 'user'
  InstallerUrl = $Object2.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.timestamp | ConvertFrom-UnixTimeSeconds
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # ReleaseNotesUrl (en-US)
  $TaskUpdate.CandidateState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = 'https://antigravity.google/docs/changelog/?tab=ide'
  }

  try {
    Import-DumplingsPlugin 'Browser.Playwright'
    $ReleaseNotesHtml = Use-PlaywrightPage -Stealth -Headless {
      param($Page)

      $null = Open-PlaywrightPage -Page $Page -Uri 'https://antigravity.google/docs/changelog/?tab=ide'
      Read-PlaywrightLocator -Page $Page -Selector "xpath=//div[@id='panel-ide']//div[contains(@class, 'rn-version-col')][.//a[normalize-space(.)='v$($TaskUpdate.CandidateState.Version)']]/following-sibling::div[contains(@class, 'rn-card')]" -Optional -TimeoutMilliseconds 10000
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
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
