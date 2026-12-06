param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.activequerybuilder.com/news.php?num=5&sec=4&tpl=rss-ads-history-rich.tpl&xml=1'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1[0].title, 'v\.(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = 'https://www.activedbsoft.com/files/sqlquerytool.exe'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = 'https://www.activedbsoft.com/files/sqlquerytool-x64.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1[0].pubDate | Get-Date -AsUTC

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1[0].description.InnerXml | ConvertFrom-Html | Get-TextContent | Format-Text
    }

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object1[0].link
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
