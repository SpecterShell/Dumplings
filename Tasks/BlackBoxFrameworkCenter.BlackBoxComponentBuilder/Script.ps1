param($Context)

$Object1 = curl -fSsLA $DumplingsInternetExplorerUserAgent 'https://blackboxframework.org/index.php?cID=goto-download-page,en-us' | Join-String -Separator "`n"
$Object2 = $Object1 | Get-EmbeddedLinks

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'inno'
  InstallerUrl  = Join-Uri 'https://blackboxframework.org' $Object2.Where({ $_.outerHTML -match 'Stable version (?<Version>\d+(?:\.\d+)+), Setup' }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = $Matches['Version']

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [regex]::Match($Object1, 'release is Version \d+(?:\.\d+)+ \(Build \d+, (?<ReleaseDate>\d{1,2}-[A-Za-z]+-\d{4})\)').Groups['ReleaseDate'].Value | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrl = Join-Uri 'https://blackboxframework.org' $Object2.Where({ $_.href -eq "stable/blackbox-$($Context.CurrentState.Version)-changes.html" }, 'First')[0].href
    }

    # ReleaseNotesUrl (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = curl -fSsLA $DumplingsInternetExplorerUserAgent $ReleaseNotesUrl | Join-String -Separator "`n" | ConvertFrom-Html | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
