param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://download.todesktop.com/2108257l5oobyoe/td-latest.json'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.artifacts.nsis.x64.url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.createdAt.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  # ReleaseNotesUrl
  $Context.CurrentState.Locale += [ordered]@{
    Key   = 'ReleaseNotesUrl'
    Value = 'https://www.todesktop.com/changelog'
  }

  try {
    $ReleaseNotesUrl = "https://www.todesktop.com/changelog/builder/v$($Context.CurrentState.Version)"

    $Object1 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.SelectSingleNode('.//div[@class="prose"]') | Get-TextContent | Format-Text
    }

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
