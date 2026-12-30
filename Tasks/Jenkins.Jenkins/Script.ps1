param($Context)

# Version
$Context.CurrentState.Version = (Invoke-RestMethod -Uri 'https://updates.jenkins.io/stable/latestCore.txt').Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = "https://get.jenkins.io/windows-stable/$($Context.CurrentState.Version)/jenkins.msi"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  $Context.InstallerFiles[$Update.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Update.CandidateState.Installer[0].InstallerUrl

  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $Update.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  try {
    $Release = Invoke-GitHubApi -Uri "https://api.github.com/repos/jenkinsci/jenkins/releases/tags/jenkins-$($Update.CandidateState.Version)"

    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://www.jenkins.io/changelog-stable/#v$($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
