param($Context)

$Feed = Invoke-DumplingsTaskSource
$Windows = $Feed.Platforms['windows-x86_64']
if (!$Windows) { throw 'The Shuitun feed is missing the Windows x64 update.' }

# Version
$Context.CurrentState.Version = $Feed.Version -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Windows.Url -replace '\.zip$', '.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetimeoffset]::Parse($Feed.Published, [Globalization.CultureInfo]::InvariantCulture).UtcDateTime

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Feed.Notes | Convert-MarkdownToHtml | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
