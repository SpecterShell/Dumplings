param($Context)

# Should be a POST request, but use GET for convenience
$Object1 = Invoke-RestMethod -Uri 'https://web.botim.me/user/signup2/checkversion.json' -Headers @{ 'AES-HASH' = 'xxxxx' } -Body @{
  data = @{
    'devicetype' = 4
    'version'    = $Context.Status.Contains('New') ? '1.7.4' : $Context.LastState.Version
  } | ConvertTo-Json -Compress
} -ContentType 'application/json'
$Object2 = $Object1.data | ConvertFrom-Json

if ($Object2.upgradetype -eq 0) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

$Object3 = Invoke-RestMethod -Uri $Object2.desktopupgradeymlurl | ConvertFrom-Yaml

# Version
$Context.CurrentState.Version = $Object3.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Object2.desktopupgradeymlurl $Object3.files[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object3.releaseDate | Get-Date -AsUTC

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.upgradeinfo | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
