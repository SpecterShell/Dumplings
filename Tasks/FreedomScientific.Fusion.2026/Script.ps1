param($Context)

$Object1 = curl -fsSLA $DumplingsInternetExplorerUserAgent 'https://support.freedomscientific.com/Downloads/OfflineInstallers/GetInstallers?product=Fusion&version=20&language=mul&releaseType=Offline' | Join-String -Separator "`n" | ConvertFrom-Json

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrlX64 = $Object1.Where({ $_.InstallerPlatform -eq '64-bit' }, 'First')[0].InstallerLocationHTTP
}
$VersionX64 = [regex]::Match($InstallerUrlX64, '(\d+(?:\.\d+){3,})').Groups[1].Value

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $InstallerUrlArm64 = $Object1.Where({ $_.InstallerPlatform -eq 'ARM64' }, 'First')[0].InstallerLocationHTTP
}
$VersionArm64 = [regex]::Match($InstallerUrlArm64, '(\d+(?:\.\d+){3,})').Groups[1].Value

if ($VersionX64 -ne $VersionArm64) {
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: ${VersionArm64}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionX64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Object2 = curl -fsSLA $DumplingsInternetExplorerUserAgent 'https://support.freedomscientific.com/Downloads/Fusion/PreviousFeatures?version=2026' | Join-String -Separator "`n" | ConvertFrom-Html

  try {
    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("/h2[contains(text(), '$($Context.CurrentState.Version.Split('.')[0..2] -join '.')')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
