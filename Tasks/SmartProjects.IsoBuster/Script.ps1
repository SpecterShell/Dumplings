param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.isobuster.com/isobuster/onlinecheck.php' -UserAgent 'Mozilla/5.0 (compatible; IsoBuster)'
$Object2 = ([regex]::Match($Object1.Content, '(?s)<!--(.+?)-->').Groups[1].Value | ConvertFrom-Ini).'IsoBuster Online Query Response Data'

# Version
$Context.CurrentState.Version = $Object2.BUILD

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = 'https://www.isobuster.com/downloads/isobuster/isobuster_install.exe'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = 'https://www.isobuster.com/downloads/isobuster/isobuster_install_64bit.exe'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck -AllowRollback
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = Get-Date -Year $Object2.BUILD_DATE_YEAR -Month $Object2.BUILD_DATE_MONTH -Day $Object2.BUILD_DATE_DAY -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = 'https://www.isobuster.com/news/'
    }

    $Object3 = (Invoke-RestMethod -Uri 'https://www.isobuster.com/feeds/news.xml').Where({ $_.title.Contains($TaskUpdate.CandidateState.RealVersion) }, 'First')

    if ($Object3) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime ??= $Object3[0].pubDate | Get-Date -AsUTC

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object3[0].description | Format-Text
      }

      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Object3[0].link
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime, ReleaseNotes (en-US) and ReleaseNotesUrl for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
