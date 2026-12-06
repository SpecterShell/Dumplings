param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://gms.yoyogames.com/update-win.rss'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1[-1].title, '([\d\.]+)').Groups[1].Value -replace '(?<=^|\.)0+(?=\d)'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1[-1].enclosure.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1[-1].pubDate | Get-Date -AsUTC

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1[-1].description | ConvertFrom-Html | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
