param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://ide.ap-southeast-1.myhuaweicloud.com/v1/release-info/latest?sub_product_name=ai&os_type=windows&is_server=false&arch=X86-64' -Headers @{
  'X-Language'       = 'en'
  'x-requested-with' = 'XMLHttpRequest'
}

# Version
$Context.CurrentState.Version = $Object1.result.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.result.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.result.release_time | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
