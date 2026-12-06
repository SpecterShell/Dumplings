param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.ishell.cc/versions/0'

# Version
$Context.CurrentState.Version = $Object1.data.vers

# Installer
# downUrl is a signed OSS address that changes on every request. Use the stable download endpoint instead; it
# redirects to the current build, so an unchanged installer is no longer reported as a URL change.
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://api.ishell.cc/download/0/cn'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.data.createAt | Get-Date | ConvertTo-UtcDateTime -Id 'China Standard Time'

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.note | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
