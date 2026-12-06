param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://download.todesktop.com/24102250bw47iwh/td-latest.json'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  # InstallerUrl  = $Object1.artifacts.nsis.x64.url | ConvertTo-UnescapedUri
  InstallerUrl  = "https://download.spellbook.legal/versions/$($Context.CurrentState.Version)/windows/nsis/x64"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  # InstallerUrl  = $Object1.artifacts.nsis.arm64.url | ConvertTo-UnescapedUri
  InstallerUrl  = "https://download.spellbook.legal/versions/$($Context.CurrentState.Version)/windows/msi/x64"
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
