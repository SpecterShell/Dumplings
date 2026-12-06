param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://portswigger.net/Burp/Releases/CheckForUpdates?product=desktop&channel=Stable&version=0'

# Version
$Context.CurrentState.Version = $Object1.updates[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://portswigger.net/burp/releases/download?product=desktop&version=$($Context.CurrentState.Version)&type=WindowsX64"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = "https://portswigger.net/burp/releases/download?product=desktop&version=$($Context.CurrentState.Version)&type=WindowsArm64"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.updates[0].description | Format-Text
    }

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = $Object1.updates[0].releaseNotesUrl
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
      $Object2.SelectSingleNode('//*[@id="PostAdditionalInfo"]').InnerText.Trim(),
      "dddd, d MMMM yyyy 'at' HH:mm 'UTC'",
      (Get-Culture -Name 'en-US')
    ) | ConvertTo-UtcDateTime -Id 'UTC'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
