param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://netlimiter.com/versionchecker' -Body @{
  product = 'nl'
  version = $Context.Status.Contains('New') ? '5.3.17.0' : $Context.LastState.Version
} | ConvertFrom-StringData -Delimiter ':'

if (-not $Object1.Contains('version')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.fileUrl
  ProductCode  = "NetLimiter $($Context.CurrentState.Version)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = $Object1.infoUrl
    }

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.SelectSingleNode('//main//article//time').Attributes['datetime'].Value | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.SelectNodes('//main//article//div[contains(@class, "prose-content")]') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
