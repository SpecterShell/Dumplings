param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://proxyman.io/v1/apps/win/check-update' -Headers @{ 'X-NSProxy-Client' = '11' }).Data.Payload | ConvertFrom-Json

$Prefix = $Object1.feedURL

$Object2 = Invoke-RestMethod -Uri "${Prefix}latest.yml" | ConvertFrom-Yaml

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object2.files[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ReleaseNotesObjects = $Object1.changelog.Where({ $_.build_number -eq $Context.CurrentState.Version }, 'First')
    if ($ReleaseNotesObjects) {
      $ReleaseNotes = [System.Collections.Generic.List[string]]::new()
      if ($ReleaseNotesObjects[0].features) {
        $ReleaseNotes.Add("✨ Features`n$($ReleaseNotesObjects[0].features | ConvertTo-UnorderedList)")
      }
      if ($ReleaseNotesObjects[0].improves) {
        $ReleaseNotes.Add("⚡️ Improve`n$($ReleaseNotesObjects[0].improves | ConvertTo-UnorderedList)")
      }
      if ($ReleaseNotesObjects[0].bugs) {
        $ReleaseNotes.Add("🐞 Bugs`n$($ReleaseNotesObjects[0].bugs | ConvertTo-UnorderedList)")
      }
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes -join "`n`n" | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
