param($Context)

$Response = Invoke-WebRequest -Uri 'https://static.ampcode.com/windows/Amp.appinstaller'
$AppInstaller = [xml][System.Text.Encoding]::UTF8.GetString($Response.Content)

# Version
$Context.CurrentState.Version = $AppInstaller.AppInstaller.Version

# Installer
$BaseUri = $AppInstaller.AppInstaller.MainBundle.Uri -replace '/[^/]+$'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msix'
  InstallerUrl  = "$BaseUri/Amp-x64.msix"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'msix'
  InstallerUrl  = "$BaseUri/Amp-arm64.msix"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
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
