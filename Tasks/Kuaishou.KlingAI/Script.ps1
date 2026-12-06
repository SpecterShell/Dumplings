param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://kev.kuaishou.com/kev/release/checkUpdate' -Method Post -Body (
  @{
    platform  = 'win32'
    arch      = 'x64'
    osRelease = '10.0.22000'
    version   = $Context.Status.Contains('New') ? '1.3.27' : $Context.LastState.Version
    appId     = '7DzYAECbUK'
  }
)

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.downloadUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Prefix = $Object1.versionPath

    $Object2 = Invoke-RestMethod -Uri "${Prefix}latest.yml" | ConvertFrom-Yaml

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
