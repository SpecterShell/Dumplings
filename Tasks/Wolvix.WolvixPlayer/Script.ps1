param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://wolvix.tv/'

# Installer
$SetupLink = @($Object1.Links | Where-Object { $_.href -and $_.href.EndsWith('.exe') -and $_.href -match 'Wolvix' -and $_.href -match 'Player' -and $_.href -match 'setup' -and $_.href -match 'x64' })
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $SetupLink[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = (Invoke-WebRequest -Uri $Update.CandidateState.Installer[0].InstallerUrl -Method Head).Headers['Last-Modified'] | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
