param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msix'
  InstallerUrl  = Get-RedirectedUrl1st -Uri 'https://pickle.com/download/windows' -Method GET
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, 'Pickle\.Desktop_(\d+(?:\.\d+)+)_x64\.msix').Groups[1].Value

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    $HeadResponse = Invoke-WebRequest -Uri $Update.CandidateState.Installer[0].InstallerUrl -Method Head
    if ($HeadResponse.Headers['Last-Modified']) {
      # ReleaseTime
      $Update.CandidateState.ReleaseTime = [datetime]::Parse($HeadResponse.Headers['Last-Modified'][0], [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AssumeUniversal).ToUniversalTime()
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
