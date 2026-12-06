param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://download.todesktop.com/2309274alx08xhf/td-latest.json'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  # InstallerUrl  = $Object1.artifacts.nsis.x64.url | ConvertTo-UnescapedUri
  InstallerUrl  = "https://download.quillmeetings.com/builds/$([regex]::Match($Object1.artifacts.nsis.x64.path, 'Build ([a-zA-Z0-9]+)').Groups[1].Value)/windows/nsis/x64"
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
