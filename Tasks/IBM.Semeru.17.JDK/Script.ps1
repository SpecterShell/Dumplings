param($Context)

$Object1 = Invoke-GitHubApi -Uri "https://api.github.com/repos/ibmruntimes/semeru17-binaries/releases/latest"

$VersionMatches = [regex]::Match($Object1.tag_name, 'jdk-(?<Major>\d+)(?:\.(?<Minor>\d+))?(?:\.(?<Patch>\d+))?[+.](?<Build>\d+)')

$VersionBuilder = [System.Text.StringBuilder]::new($VersionMatches.Groups['Major'].Value).Append('.')
$VersionBuilder = $VersionMatches.Groups['Minor'].Success ? $VersionBuilder.Append($VersionMatches.Groups['Minor'].Value) : $VersionBuilder.Append('0')
$VersionBuilder = $VersionBuilder.Append('.')
$VersionBuilder = $VersionMatches.Groups['Patch'].Success ? $VersionBuilder.Append($VersionMatches.Groups['Patch'].Value) : $VersionBuilder.Append('0')
$VersionBuilder = $VersionBuilder.Append('.').Append($VersionMatches.Groups['Build'].Value)

# Version
$Context.CurrentState.Version = $VersionBuilder.ToString()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.msi') -and $_.name -match 'jdk' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
