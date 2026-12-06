param($Context)

$ApiVersion = $Context.Status.Contains('New') ? '0.1.2' : $Context.LastState.Version

$Body = @{
  appInfo   = @{
    name        = 'qwenworkcn'
    version     = $ApiVersion
    lastVersion = @($ApiVersion)
    arch        = 10
    archType    = 1
    channel     = 'stable'
    manual      = $true
  }
  osInfo    = @{ type = 0; arch = 1; version = '10.0.22000'; platform = 'win32' }
  userInfo  = @{ uuid = (New-Guid).Guid; uid = (New-Guid).Guid }
  checkType = 0
} | ConvertTo-Json -Depth 8 -Compress

$Object1 = Invoke-RestMethod -Uri 'https://clientupgrade.qwenwork.cn/upgrade/query' -Method Post -Body $Body -ContentType 'application/json'

if (-not $Object1.upgradeInfo) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.upgradeInfo.version

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('-')[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.upgradeInfo.updateManifest.files[0].url -replace '_x64-update-package\.7z$', '_x64.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.upgradeInfo.updateManifest.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
