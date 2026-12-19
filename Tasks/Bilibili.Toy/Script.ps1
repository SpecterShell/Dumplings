param($Context)

$BaseUrl = 'https://boss.hdslb.com/toy-cli/toy'
$VersionResponse = Invoke-WebRequest -Uri "$BaseUrl/latest/VERSION"
$RawVersion = if ($VersionResponse.Content -is [string]) { $VersionResponse.Content } else { [System.Text.Encoding]::UTF8.GetString([byte[]]$VersionResponse.Content) }
$Tag = $RawVersion.TrimStart([char]0xFEFF).Trim()

# Version
$Context.CurrentState.Version = $Tag -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'portable'
  InstallerUrl  = "$BaseUrl/releases/$Tag/toy_windows_amd64.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'portable'
  InstallerUrl  = "$BaseUrl/releases/$Tag/toy_windows_arm64.exe"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $VersionResponse.Headers['Last-Modified'][0] | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
