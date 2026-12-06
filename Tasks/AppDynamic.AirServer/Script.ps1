param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://www.airserver.com/downloads/pc/appcast.xml' -UserAgent 'AirServer? Windows/10.0.22000 (x86)' -SkipHeaderValidation
# x64
$Object2 = Invoke-RestMethod -Uri 'https://www.airserver.com/downloads/pc/appcast-x64.xml' -UserAgent 'AirServer? Windows/10.0.22000 (x64)' -SkipHeaderValidation

# Version
$Context.CurrentState.Version = $Object2.enclosure.version

if ($Object1.enclosure.version -ne $Object2.enclosure.version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: $($Object1.enclosure.version), x64: $($Object2.enclosure.version)"
  return
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerUrl         = $Object1.enclosure.url
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = $Object1.enclosure.primaryInstallationFile
    }
  )
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerUrl         = $Object2.enclosure.url
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = $Object2.enclosure.primaryInstallationFile
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.pubDate | Get-Date -AsUTC

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = $Object2.releaseNotesLink
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    $ReleaseNotesNode = $Object3.SelectSingleNode("//table[contains(., 'Version $($Context.CurrentState.Version)')][1]")
    if ($ReleaseNotesNode) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('./tr[2]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
