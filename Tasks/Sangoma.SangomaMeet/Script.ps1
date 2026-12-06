param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://meet.sangoma.com/apps/desktop/latest/windows/latest.yml'
$Object2 = $Object1 | Read-ResponseContent | ConvertFrom-Yaml

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.BaseResponse.RequestMessage.RequestUri.AbsoluteUri, '(\d+(?:\.\d+)+(?:-\d+)?)').Groups[1].Value

# RealVersion
$Context.CurrentState.RealVersion = $Object2.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = Join-Uri "https://meet.sangoma.com/apps/desktop/$($Context.CurrentState.Version)/windows/" $Object2.files.Where({ $_.url.Contains('ia32') }, 'First')[0].url | Split-Uri -LeftPart Path
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri "https://meet.sangoma.com/apps/desktop/$($Context.CurrentState.Version)/windows/" $Object2.files.Where({ $_.url.Contains('x64') }, 'First')[0].url | Split-Uri -LeftPart Path
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
