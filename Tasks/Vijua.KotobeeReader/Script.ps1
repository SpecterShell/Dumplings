param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://files.kotobee.com/reader/releases/releases.json'

# Version
$Context.CurrentState.Version = $Object1.latest

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://files.kotobee.com/reader/releases/kotobeereader-$($Context.CurrentState.Version)-win.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.releases.Where({ try { $_.version -eq $Context.CurrentState.Version } catch {} }, 'First')[0].description | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
