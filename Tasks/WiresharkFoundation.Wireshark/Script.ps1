param($Context)

# x64
$Object1 = @(Invoke-RestMethod -Uri "https://www.wireshark.org/update/0/Wireshark/$($Context.Status.Contains('New') ? '4.4.5' : $Context.LastState.Version)/Windows/x86-64/en-US/stable.xml")
# arm64
$Object2 = @(Invoke-RestMethod -Uri "https://www.wireshark.org/update/0/Wireshark/$($Context.Status.Contains('New') ? '4.4.5' : $Context.LastState.Version)/Windows/arm64/en-US/stable.xml")

if ($Object1[0].enclosure.version -ne $Object2[0].enclosure.version) {
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object1[0].enclosure.version)"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: $($Object2[0].enclosure.version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object1[0].enclosure.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1[0].enclosure.url
}
# The MSI aborts in LaunchConditions when the Visual C++ Redistributable is missing
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $Object1[0].enclosure.url -replace '\.exe$', '.msi'
  Dependencies  = [ordered]@{
    PackageDependencies = @(
      [ordered]@{
        PackageIdentifier = 'Microsoft.VCRedist.2015+.x64'
      }
    )
  }
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object2[0].enclosure.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1[0].pubDate | Get-Date -AsUTC

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = $Object1[0].releaseNotesLink
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object3.SelectSingleNode('//h2[@id="_whats_new"]/following-sibling::div[@class="sectionbody"]') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
