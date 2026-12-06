param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.qualibyte.com/pixelformer/download.html'

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Content, 'Current version: (.+?)<').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.qualibyte.com/' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//table[@class='news']/tr[contains(./td[@class='content'], '$($Context.CurrentState.Version)')]")
    # Remove download button
    $ReleaseNotesNode.SelectNodes('./td[@class="content"]//a[contains(text(), "Download")]').ForEach({ $_.Remove() })

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
      [regex]::Match($ReleaseNotesNode.SelectSingleNode('./td[@class="date"]').InnerText, '(\d{1,2}\.\d{1,2}\.\d{4})').Groups[1].Value,
      'dd.MM.yyyy',
      $null
    ).ToString('yyyy-MM-dd')

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesNode.SelectSingleNode('./td[@class="content"]') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
