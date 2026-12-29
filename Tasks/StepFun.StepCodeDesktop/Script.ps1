param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://static-openapi.stepfun.com/stepcode-desktop/latest.json'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Object1.assets -Predicate { $_.platform -eq 'win32' -and $_.arch -eq 'x64' -and $_.kind -eq 'nsis' } -Label 'Windows x64 NSIS installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $X64Asset.url
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Object1.publishedAt | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
