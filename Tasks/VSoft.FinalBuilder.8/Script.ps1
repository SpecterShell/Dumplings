param($Context)

$DownloadPage = (Invoke-WebRequest -Uri 'https://www.finalbuilder.com/downloads/finalbuilder').Content
if ($DownloadPage -notmatch '(https://downloads\.finalbuilder\.com/downloads/finalbuilder/8\d+/FB8\d+_\d+\.exe)') {
  throw 'Failed to find FinalBuilder 8 installer link on https://www.finalbuilder.com/downloads/finalbuilder'
}
$InstallerUrl = $Matches[1]

if ($DownloadPage -notmatch 'v(8\.\d+\.\d+\.\d+)') {
  throw 'Failed to find FinalBuilder 8 version on https://www.finalbuilder.com/downloads/finalbuilder'
}

# Version
$Context.CurrentState.Version = $Matches[1]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture           = 'x86'
  InstallerType          = 'inno'
  InstallerUrl           = $InstallerUrl
  AppsAndFeaturesEntries = @(
    [ordered]@{
      DisplayName = "FinalBuilder $($Context.CurrentState.Version)"
    }
  )
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    $HistoryUrl = if ($DownloadPage -match 'href="(/downloads/finalbuilder/finalbuilder-8\d*-version-history)"') {
      "https://www.finalbuilder.com$($Matches[1])"
    } else {
      'https://www.finalbuilder.com/downloads/finalbuilder/finalbuilder-8-version-history'
    }

    $HistoryHtml = (Invoke-WebRequest -Uri $HistoryUrl).Content
    $EscapedVersion = [regex]::Escape($Update.CandidateState.Version)
    if ($HistoryHtml -match "(?is)<h3><a[^>]*>\s*FinalBuilder\s+${EscapedVersion}\s*</a></h3>\s*<p>\s*(\d+)(?:st|nd|rd|th)?\s+([A-Za-z]+),?\s+(\d{4})\s*</p>(.*?)(?=<h3>|</div>)") {
      # ReleaseTime
      $Update.CandidateState.ReleaseTime = [datetime]::ParseExact("$($Matches[1]) $($Matches[2]) $($Matches[3])", 'd MMMM yyyy', [System.Globalization.CultureInfo]::InvariantCulture)

      # ReleaseNotes (en-US)
      $ReleaseNotes = $Matches[4] | ConvertFrom-Html | Get-TextContent | Format-Text
      if ($ReleaseNotes) {
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }
      }
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $HistoryUrl
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
