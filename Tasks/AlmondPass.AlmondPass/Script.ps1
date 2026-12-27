param($Context)

$Response1 = Invoke-WebRequest -Uri 'https://almondpass.com/downloads/'
$Object1 = $Response1 | ConvertFrom-Html

# Version
$Versions = $Response1.Links | ForEach-Object { if ($_.href -match 'almondpass_(\d+(?:\.\d+)+)_x64\.msi/?$') { $Matches[1] } }
$Context.CurrentState.Version = $Versions | Select-Object -Unique | Sort-Object -Property { [ChunkVersion]$_ } -Bottom 1

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'msi'
  InstallerUrl  = "https://almondpass.com/downloads/almondpass_$($Context.CurrentState.Version)_x64.msi"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  # The page names the marketing version; Windows Installer caps ProductVersion, so the manifest version is read from the MSI.
  $Context.InstallerFiles[$Update.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Update.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  Import-DumplingsPlugin 'Installer.MSI'
  $Update.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

  try {
    # ReleaseTime
    $VersionFact = $Object1.SelectSingleNode('//section[@id="windows"]//dl[contains(@class,"release_facts")]//dt[starts-with(normalize-space(),"Version")]/following-sibling::dd[1]').InnerText
    if ($VersionFact -match ',\s*(\d+\s+\w+\s+\d{4})\s*$') {
      $Update.CandidateState.ReleaseTime = [datetime]::ParseExact($Matches[1], 'd MMMM yyyy', (Get-Culture -Name 'en-GB')) | ConvertTo-UtcDateTime -Id 'UTC'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
