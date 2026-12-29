param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.anyrail.com/download' -Headers @{ 'Accept-Language' = 'en-US,en;q=0.9' }
$Html = $Object1.Content | ConvertFrom-Html
$DownloadLink = $Html.SelectSingleNode("//div[@class='downloadbutton']//a[contains(@href, '/downloads/AnyRail/')]").Attributes['href'].Value
$Match = [regex]::Match($DownloadLink, '/downloads/AnyRail/[^"''\s]+/AnyRail([\d.]+)\.msi')

# Version
$Context.CurrentState.Version = $Match.Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msi'
  InstallerUrl  = Join-Uri 'https://www.anyrail.com/download' $Match.Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context
if ($TaskUpdate.NeedsMetadata) {
  try {
    $MinorVersion = ($TaskUpdate.CandidateState.Version -split '\.')[0..1] -join '.'
    $HistoryNode = $Html.SelectSingleNode("//aside//li[b[starts-with(normalize-space(.), '$($TaskUpdate.CandidateState.Version)') or starts-with(normalize-space(.), '$MinorVersion')]]")
    if ($HistoryNode) {
      $TitleNode = $HistoryNode.SelectSingleNode('./b')
      if ($TitleNode) {
        $TitleNode.Remove() | Out-Null
      }

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $HistoryNode | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
