param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://download.onlook.com/latest/windows' -Method Head

# Version
$Context.CurrentState.Version = [regex]::Match($Object1.Headers.'Content-Disposition'[0], 'Onlook-(\d+(?:\.\d+)+)-x64\.exe').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.onlook.com/latest/windows'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # ReleaseNotesUrl
  $Context.CurrentState.Locale += [ordered]@{
    Key   = 'ReleaseNotesUrl'
    Value = 'https://github.com/onlook-dev/onlook/releases'
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
