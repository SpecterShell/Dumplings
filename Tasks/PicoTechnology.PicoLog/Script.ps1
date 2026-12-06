param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://updates-api.picotech.com/api/v3/Releases/PicoLog/PicoLog?Os=Windows&Architecture=AMD64&EnableBetaVersions=False&GetLatestVersion=True'

# Version
$Context.CurrentState.Version = $Object1[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1[0].releaseDate.ToUniversalTime()


    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = @"
New features
$($Object1[0].newFeatures | ConvertTo-UnorderedList)

Bug fixes
$($Object1[0].bugFixes | ConvertTo-UnorderedList)
"@ | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
