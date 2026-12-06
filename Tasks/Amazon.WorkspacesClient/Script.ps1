param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://d2td7dqidlhjx7.cloudfront.net/prod/global/windows/WorkSpacesAppCastx64.xml'

# Version
$Context.CurrentState.Version = $Object1.enclosure.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.enclosure.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
      $Object1.pubDate,
      [string[]]@(
        'ddd MMM d HH:mm:ss "PDT" yyyy',
        'ddd MMM d HH:mm:ss "PST" yyyy'
      ),
      (Get-Culture -Name 'en-US')
    ) | ConvertTo-UtcDateTime -Id 'Pacific Standard Time'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = $Object1.releaseNotesLink
    }

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("/html/body/ul/li/h2[contains(text(), '$($Context.CurrentState.Version.Split('.')[0..2] -join '.')')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
