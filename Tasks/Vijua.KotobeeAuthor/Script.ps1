param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://files.kotobee.com/author/releases/releases.json'
$Release = $Object1.releases[-1]

# Version
$Context.CurrentState.Version = $Release.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://files.kotobee.com/author/releases/kotobeeauthor-$($Context.CurrentState.Version)-win32.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://files.kotobee.com/author/releases/kotobeeauthor-$($Context.CurrentState.Version)-win64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Release.date | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    if (-not [string]::IsNullOrWhiteSpace($Release.notes)) {
      # ReleaseNotesUrl (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $Release.notes
      }
    }

    if (-not [string]::IsNullOrWhiteSpace($Release.description)) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Release.description
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
