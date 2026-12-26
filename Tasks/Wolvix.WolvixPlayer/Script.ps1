param($Context)

$Appcast = Invoke-RestMethod -Uri 'https://wolvix.tv/download/latest-windows.json'
$Payload = $Appcast.payload | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Payload.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Payload.url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = [datetimeoffset]::FromUnixTimeSeconds([long]$Payload.issued_at).UtcDateTime
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
