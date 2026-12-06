param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.splayer.org/stable/latest.json'

# Version
$Context.CurrentState.Version = $Object1.name

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.files.win32.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.createdAt.ToUniversalTime()

    $ReleaseNotes = $Object1.releaseNotes.Split('<!---->')
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes[0] | Format-Text
    }
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes[1] | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
