param($Context)

$Feed = Invoke-WebRequest -Uri 'https://compunity.ai/download/update-windows.json' | Read-ResponseContent | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Feed.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'inno'
  InstallerUrl  = "https://compunity.ai/download/compunity-$($Context.CurrentState.Version)-setup-en.exe"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Feed.datum | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
