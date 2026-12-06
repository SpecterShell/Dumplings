param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://ams.ecosia-browser.net/api/getLatest/0aac13df-2a94-4570-8229-285102897d3d/win/?channelprofilename=PROD&arch=x86'

# x64
$Object2 = Invoke-RestMethod -Uri 'https://ams.ecosia-browser.net/api/getLatest/0aac13df-2a94-4570-8229-285102897d3d/win/?channelprofilename=PROD&arch=x64'

if ($Object1.Version -ne $Object2.Version) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.Version)"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.Version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object2.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.LocationUri.Replace('//browser.ecosia.org/', '//app-cms-repo.ecosia-browser.net/')
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.LocationUri.Replace('//browser.ecosia.org/', '//app-cms-repo.ecosia-browser.net/')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.UpdateDate.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
