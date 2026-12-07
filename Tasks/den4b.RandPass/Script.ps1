param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.den4b.com/changelogs/randpass' | ConvertFrom-Html

# Version
$Context.CurrentState.Version = $Object1.SelectNodes('//tbody[@class="changelogVersionBlock" and contains(./tr[1]/@class, "bg-success")][1]/tr[1]/td[1]/strong').InnerText.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://www.den4b.com/download/randpass/installer/$($Context.CurrentState.Version)?token=winget"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.SelectSingleNode("//tbody[@id='v$($TaskUpdate.CandidateState.Version)']/tr[1]/td[2]").InnerText.Trim() | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = (Invoke-RestMethod -Uri 'https://www.den4b.com/news.atom').Where({ $_.title.Contains('RandPass') -and $_.title.Contains($TaskUpdate.CandidateState.Version) }, 'First')

    if ($Object2) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object2[0].content.'#text' | ConvertFrom-Html | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
