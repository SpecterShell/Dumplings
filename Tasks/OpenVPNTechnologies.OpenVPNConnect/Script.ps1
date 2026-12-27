param($Context)

$Object1 = Invoke-WebRequest -Uri "https://packages.openvpn.net/connect/v3/updates/$($Context.Status.Contains('New') ? '3.6.0' : $Context.LastState.Version)/MSI.txt" -MaximumRetryCount 0 -SkipHttpErrorCheck

if ($Object1.StatusCode -ne 200) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

$Object2 = $Object1.Content -replace '(?s)(?<=</SoftwareUpdate>).+' | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = $Object2.SoftwareUpdate.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object2.SoftwareUpdate.ContentURLx86
}
# x64
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.SoftwareUpdate.ContentURL
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  foreach ($Installer in $TaskUpdate.CandidateState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    # RealVersion
    Import-DumplingsPlugin 'Installer.MSI'
    $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromMsi

    # Avoid 429
    Start-Sleep -Seconds 60
  }

  try {
    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = '"' + $Object2.SoftwareUpdate.ReleaseNotes + '"' | ConvertFrom-Json | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
