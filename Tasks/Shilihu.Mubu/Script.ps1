param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api2.mubu.com/v3/api/desktop_client/latest_version'

# Version
$Context.CurrentState.Version = $Object1.data.windows

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://assets.mubu.com/client/$($Context.CurrentState.Version)/win/Mubu-$($Context.CurrentState.Version)-ia32.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://assets.mubu.com/client/$($Context.CurrentState.Version)/win/Mubu-$($Context.CurrentState.Version)-x64.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if ($Global:DumplingsStorage.Contains('Mubu') -and $Global:DumplingsStorage.Mubu.Contains($Context.CurrentState.Version)) {
      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $Global:DumplingsStorage.Mubu[$Context.CurrentState.Version].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
