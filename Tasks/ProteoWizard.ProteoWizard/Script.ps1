param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://proteowizard.sourceforge.io/releases/bt83.xml'

$Artifact = [string]$Object1.artifacts.artifact.Where({ $_ -like '*/content/ProteoWizard-WithVendorSdks-Setup-*.exe' }, 'First')
if ($Artifact -notmatch '/guestAuth/app/rest/builds/id:(?<BuildId>\d+)/artifacts/content/(?<FileName>ProteoWizard-WithVendorSdks-Setup-(?<Version>\d+\.\d+\.\d+)-[0-9a-f]+\.exe)') {
  throw "No ProteoWizard x64 MSI artifact was found in bt83.xml: $Artifact"
}

# Version
$Context.CurrentState.Version = $Matches.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = "https://mc-tca-01.s3.us-west-2.amazonaws.com/ProteoWizard/bt83/$($Matches.BuildId)/$($Matches.FileName)"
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
