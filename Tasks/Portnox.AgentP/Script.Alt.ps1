param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://mobilecentraal.portnox.com/AgentpBackEndEnrollment/CheckForUpdates' -Method Post -Body (
  @{
    ClientVersion = $Context.Status.Contains('New') ? '1.1.290' : $Context.LastState.Version
    OsType        = 2
  } | ConvertTo-Json -Compress
) -ContentType 'application/json'

if ($null -eq $Object1.UpdateOptions) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.UpdateOptions.LatestVersionNumber

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = 'https://clear.portnox.com/enduser/DownloadAgentPForOsAndPackageType?osType=2&packageType=Windows_x86'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = 'https://clear.portnox.com/enduser/DownloadAgentPForOsAndPackageType?osType=2&packageType=Windows_x64'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
