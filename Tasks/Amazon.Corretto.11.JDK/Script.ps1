param($Context)

$Object1 = Invoke-GitHubApi -Uri "https://api.github.com/repos/corretto/corretto-11/releases/latest"

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('.')[0..3] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://corretto.aws/downloads/resources/$($Context.CurrentState.Version)/amazon-corretto-$($Context.CurrentState.Version)-windows-x86.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://corretto.aws/downloads/resources/$($Context.CurrentState.Version)/amazon-corretto-$($Context.CurrentState.Version)-windows-x64.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
