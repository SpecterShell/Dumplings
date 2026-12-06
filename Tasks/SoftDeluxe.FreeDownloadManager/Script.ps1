param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://up.freedownloadmanager.org/fdm6/checkupdate/' -Body @{
  os             = 'windows'
  osversion      = '10.0'
  osarchitecture = 'x86_64'
  architecture   = 'x86_64'
  version        = $Context.Status.Contains('New') ? '6.31.0.6586' : $Context.LastState.Version
  uuid           = '00000000-0000-0000-0000-000000000000'
  initiator      = '2'
}

if ([string]::IsNullOrWhiteSpace($Object1.version)) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.downloadURL
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.changelogPlain | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
