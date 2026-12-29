param($Context)

$Feed = Invoke-RestMethod -Uri 'https://downloads.pickle.com/prod/windows/x64/feed.json'
$Payload = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($Feed.payload)) | ConvertFrom-Json

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msix'
  InstallerUrl  = $Payload.bundle.url
}

# Version
$Context.CurrentState.Version = [regex]::Match($Payload.bundle.url, 'Pickle\.Desktop_(\d+(?:\.\d+)+)_x64\.msix').Groups[1].Value

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    if ($Payload.issued_at) {
      # ReleaseTime
      $Update.CandidateState.ReleaseTime = [datetimeoffset]::FromUnixTimeSeconds([long]$Payload.issued_at).UtcDateTime
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
