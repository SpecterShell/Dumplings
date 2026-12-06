param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://download.todesktop.com/231013edhal6kvv/td-latest.json'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.artifacts.nsis.x64.url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object1.artifacts.nsis.arm64.url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.createdAt.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
