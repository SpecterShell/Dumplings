param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://ke.yuanfudao.com/tutor-app-version/api/apps/products/542'

# Version
$Context.CurrentState.Version = $Object1.current

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.updatedTime | ConvertFrom-UnixTimeMilliseconds
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
