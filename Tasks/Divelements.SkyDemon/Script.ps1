param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.skydemon.aero/start/windows'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  InstallerUrl  = Join-Uri 'https://www.skydemon.aero' $Object1.Links.Where({ $_.outerHTML -match 'Download SkyDemon (?<Version>\d+(?:\.\d+)+) for Windows' }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = $Matches['Version']

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($Object1.Content, 'Released on (?<ReleaseDate>\d{1,2}\W+[A-Za-z]+\W+20\d{2})').Groups['ReleaseDate'].Value | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.skydemon.aero/help/versionhistory?embedded=true' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//div[contains(@class, 'version') and ./h3[contains(text(), '$($TaskUpdate.CandidateState.Version)')]]")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($ReleaseNotesNode.SelectSingleNode('./*[@class="releasedate"]').InnerText, '(\d{1,2}\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('./*[@class="changelist"]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
