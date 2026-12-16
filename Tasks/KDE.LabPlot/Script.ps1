param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://labplot.org/pages/download/'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') -and $_.href.Contains('x86_64') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $ChangeLog = Invoke-RestMethod -Uri 'https://invent.kde.org/education/labplot/-/raw/master/ChangeLog'
    $ReleaseNotesMatch = [regex]::Match($ChangeLog, "(?ms)^-----" + [regex]::Escape($TaskUpdate.CandidateState.Version) + "\s*\(([^)]+)\)\s*-----\r?\n(.*?)(?=^-----|\z)")

    if ($ReleaseNotesMatch.Success) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = $ReleaseNotesMatch.Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesMatch.Groups[2].Value.Trim() | Format-Text
      }
      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = 'https://invent.kde.org/education/labplot/-/blob/master/ChangeLog'
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime, ReleaseNotes (en-US) and ReleaseNotesUrl for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    foreach ($Installer in $TaskUpdate.CandidateState.Installer) {
      # InstallerSha256
      $Installer['InstallerSha256'] = (Invoke-RestMethod -Uri "$($Installer.InstallerUrl).sha256").Split()[0].ToUpper()
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
