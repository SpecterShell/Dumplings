param($Context)

$Object1 = $Global:DumplingsStorage.SapMachineBuilds.assets.'27'.releases.Where({ $_.jre.Contains('windows-x64-installer') }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.tag -replace '^sapmachine-'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.jre.'windows-x64-installer'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  try {
    $Object2 = Invoke-GitHubApi -Uri "https://api.github.com/repos/SAP/SapMachine/releases/tags/$($Object1.tag)"

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.published_at.ToUniversalTime()

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object2.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
