param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://mc-tca-01.s3.us-west-2.amazonaws.com/releases/bt83-archive.json'

# Monthly archive releases are permanent; beta builds expire
$Release = $Object1.releases.Where({ $_.artifacts -like 'ProteoWizard-WithVendorSdks-Setup-*.exe' }, 'First')[0]
$Artifact = [string]$Release.artifacts.Where({ $_ -like 'ProteoWizard-WithVendorSdks-Setup-*.exe' }, 'First')[0]
if ($Artifact -notmatch '^ProteoWizard-WithVendorSdks-Setup-(?<Version>\d+\.\d+\.\d+-[0-9a-f]+)\.exe$') {
  throw "No ProteoWizard archived x64 installer artifact was found: $Artifact"
}

# Version
$Context.CurrentState.Version = $Matches.Version

# Installer
$InstallerConfig = $Release.artifactsConfig ?? 'bt83'
$InstallerBuildId = $Release.artifactsBuildId ?? $Release.buildId
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = "https://mc-tca-01.s3.us-west-2.amazonaws.com/ProteoWizard/$InstallerConfig/$InstallerBuildId/$Artifact"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    Submit-DumplingsTaskManifest -Context $Context
  }
}
