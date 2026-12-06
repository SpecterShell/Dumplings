param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://dl-agent.pstmn.io/update/status' -Body @{
  channel        = 'stable'
  currentVersion = $Context.Status.Contains('New') ? '0.4.43' : $Context.LastState.Version
  arch           = '64'
  platform       = 'win64'
} -StatusCodeVariable 'StatusCode'

if ($StatusCode -eq 204) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.pub_date.ToUniversalTime()

    # ReleaseNotes (en-US)
    # $Context.CurrentState.Locale += [ordered]@{
    #   Locale = 'en-US'
    #   Key    = 'ReleaseNotes'
    #   Value  = $Object1.notes | Convert-MarkdownToHtml | Get-TextContent | Format-Text
    # }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
