param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://licenses.graphpad.com/updates' -Body @{
  version       = $Context.Status.Contains('New') ? '10.4.2': ($Context.LastState.Version.Split('.')[0..2] -join '.')
  build         = $Context.Status.Contains('New') ? '633' : $Context.LastState.Version.Split('.')[3]
  platform      = 'Windows'
  osVersion     = '10.0.22000'
  osBitVersion  = '64'
  configuration = 'full'
} | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.SB5UPDATE.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Object1.SB5UPDATE.Setup "InstallPrism$($Context.CurrentState.Version.Split('.')[0]).msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.SB5UPDATE.Description | Format-Text
    }

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object1.SB5UPDATE.ReleaseNotes
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
