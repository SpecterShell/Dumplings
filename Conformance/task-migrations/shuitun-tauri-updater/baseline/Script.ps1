param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://releases.shuitunapp.com/latest.json'

# Version
$Context.CurrentState.Version = $Object1.version -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.platforms.'windows-x86_64'.url -replace '\.zip$', '.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.pub_date.ToUniversalTime()

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.notes | Convert-MarkdownToHtml | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
